import { Buffer } from "node:buffer";
import type {
  PlayerAuditSink, PlayerGrant, PlayerGrantProvider, SecurityAuditRecord,
  VerifiedPlayerSession, PrincipalKind, PrincipalStatus, SessionStatus
} from "./player-authorization.js";

export interface SqlQueryResult<Row> { readonly rows: readonly Row[]; }
export interface SqlExecutor {
  query<Row>(sql: string, parameters?: readonly unknown[]): Promise<SqlQueryResult<Row>>;
}
type SessionRow = {
  session_id: string; principal_id: string; principal_kind: PrincipalKind;
  principal_status: PrincipalStatus; session_status: SessionStatus;
  issued_at: Date | string; expires_at: Date | string;
  active_person_id: number | null; principal_person_id: number | null;
  authentication_strength: string; policy_version: string;
  correlation_id: string | null; policy_active: boolean;
};
type RoleRow = { role_code: string };
type GrantRow = {
  grant_id: string; action: string; resource_pattern: string; purpose: string;
  effect: "allow" | "deny"; principal_id: string | null;
  principal_kind: PrincipalKind | null; role_code: string | null;
  expires_at: Date | string | null;
};
const asDate = (value: Date | string): Date => value instanceof Date ? value : new Date(value);

/** Async PostgreSQL session verifier. Only the SHA-256 digest reaches SQL. */
export class PostgresPlayerSessionVerifier {
  constructor(private readonly db: SqlExecutor) {}
  async verify(credential: string): Promise<VerifiedPlayerSession | null> {
    if (!credential) return null;
    const digest = Buffer.from(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(credential)));
    const result = await this.db.query<SessionRow>(`
      SELECT s.session_id, p.principal_id, p.principal_kind, p.status AS principal_status,
             s.status AS session_status, s.issued_at, s.expires_at, s.active_person_id,
             p.person_id AS principal_person_id, s.authentication_strength,
             s.policy_version, s.correlation_id, pv.active AS policy_active
      FROM sw_auth.session s
      JOIN sw_auth.principal p ON p.principal_id=s.principal_id
      JOIN sw_auth.policy_version pv ON pv.policy_version=s.policy_version
      WHERE s.credential_digest=$1
    `,[digest]);
    const row=result.rows[0];
    if(!row)return null;
    const rolesResult=await this.db.query<RoleRow>(`
      SELECT role_code FROM sw_auth.principal_role
      WHERE principal_id=$1 AND revoked_at IS NULL ORDER BY role_code
    `,[row.principal_id]);
    const roles=new Set(rolesResult.rows.map(item=>item.role_code));
    if(row.principal_kind==="officer" &&
      (row.principal_person_id===null || row.active_person_id!==row.principal_person_id)) return null;
    const status:SessionStatus=!row.policy_active && row.session_status==="active" ? "restricted" : row.session_status;
    return Object.freeze({
      sessionId:row.session_id, principalId:row.principal_id,
      principalKind:row.principal_kind, principalStatus:row.principal_status,
      sessionStatus:status, issuedAt:asDate(row.issued_at), expiresAt:asDate(row.expires_at),
      roles, activePersonId:row.active_person_id,
      authenticationStrength:row.authentication_strength, policyVersion:row.policy_version,
      correlationId:row.correlation_id
    });
  }
}

/** Durable BP42 audit writer. Call only inside an explicitly authorized runtime. */
export class PostgresPlayerAuditSink implements PlayerAuditSink {
  constructor(private readonly db: SqlExecutor) {}
  async append(record: SecurityAuditRecord): Promise<void> {
    await this.db.query(`
      INSERT INTO sw_auth.audit
        (decided_at,principal_id,session_id,action,resource,purpose,allowed,reason,policy_version)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)
    `,[record.decidedAt,record.principalId,record.sessionId,record.action,
      record.resource,record.purpose,record.allowed,record.reason,record.policyVersion]);
  }
}

/** Loads only grants matching the verified session and requested scope. */
export class PostgresPlayerGrantProvider implements PlayerGrantProvider {
  constructor(private readonly db: SqlExecutor) {}
  async matching(input: {
    session: VerifiedPlayerSession; action: string; resource: string; purpose: string; at: Date;
  }): Promise<readonly PlayerGrant[]> {
    const result=await this.db.query<GrantRow>(`
      SELECT grant_id,action,resource_pattern,purpose,effect,principal_id,
             principal_kind,role_code,expires_at
      FROM sw_auth.matching_permission_grants($1,$2,$3,$4,$5)
    `,[input.session.sessionId,input.action,input.resource,input.purpose,input.at]);
    return Object.freeze(result.rows.map(row=>Object.freeze({
      action:row.action,resourcePattern:row.resource_pattern,purpose:row.purpose,
      effect:row.effect,principalId:row.principal_id,principalKind:row.principal_kind,
      role:row.role_code,expiresAt:row.expires_at===null?null:asDate(row.expires_at)
    })));
  }
}

export interface SqlTransactionalExecutor extends SqlExecutor {
  transaction<T>(operation: (transaction: SqlExecutor) => Promise<T>): Promise<T>;
}
export interface IssuedPlayerSession {
  readonly sessionId: string; readonly principalId: string; readonly credential: string;
  readonly issuedAt: Date; readonly expiresAt: Date; readonly policyVersion: string;
}
function uuid(): string { return crypto.randomUUID(); }
function opaqueCredential(): string {
  const bytes=crypto.getRandomValues(new Uint8Array(32));
  let binary="";
  for(const byte of bytes) binary+=String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/g,"");
}
const UUID_RE=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Game-native session issuance and revocation; transactions are caller-controlled. */
export class PostgresPlayerSessionLifecycle {
  constructor(private readonly db: SqlTransactionalExecutor) {}

  async issueInTransaction(tx: SqlExecutor, principalId: string, options: {
    lifetimeMs?: number; activePersonId?: number | null;
    authenticationStrength?: "standard" | "strong" | "recovery"; now?: Date;
  } = {}): Promise<IssuedPlayerSession> {
    if(!UUID_RE.test(principalId)) throw new TypeError("principal_id must be a UUID");
    const lifetimeMs=options.lifetimeMs ?? 12*60*60*1000;
    if(!Number.isFinite(lifetimeMs)||lifetimeMs<=0) throw new RangeError("lifetime must be positive");
    const strength=options.authenticationStrength ?? "standard";
    if(!["standard","strong","recovery"].includes(strength)) throw new RangeError("unsupported authentication strength");
    const issuedAt=options.now ?? new Date();
    if(!(issuedAt instanceof Date)||!Number.isFinite(issuedAt.getTime())) throw new RangeError("now must be a valid date");
    const activePersonId=options.activePersonId ?? null;
    if(activePersonId!==null&&(!Number.isInteger(activePersonId)||activePersonId<=0)) throw new RangeError("active_person_id must be positive");
    const expiresAt=new Date(issuedAt.getTime()+lifetimeMs);
    if(!Number.isFinite(expiresAt.getTime())) throw new RangeError("session expiry is outside the supported date range");
    const credential=opaqueCredential();
    const digest=Buffer.from(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(credential)));
    const sessionId=uuid();
    const correlationId=uuid();

    const principal=await tx.query<{status:string}>(`
      SELECT status FROM sw_auth.principal WHERE principal_id=$1 FOR SHARE
    `,[principalId]);
    if(principal.rows[0]?.status!=="active") throw new Error("principal is missing or not active");
    const policy=await tx.query<{policy_version:string}>(`
      SELECT policy_version FROM sw_auth.policy_version WHERE active=true FOR SHARE
    `);
    if(!policy.rows[0]) throw new Error("no active authorization policy");
    const policyVersion=policy.rows[0].policy_version;
    await tx.query(`
      INSERT INTO sw_auth.session
        (session_id,principal_id,credential_digest,status,issued_at,expires_at,
         active_person_id,authentication_strength,policy_version,correlation_id)
      VALUES ($1,$2,$3,'active',$4,$5,$6,$7,$8,$9)
    `,[sessionId,principalId,digest,issuedAt,expiresAt,activePersonId,strength,policyVersion,correlationId]);
    return Object.freeze({sessionId,principalId,credential,issuedAt,expiresAt,policyVersion});
  }

  async issue(principalId: string, options: {
    lifetimeMs?: number; activePersonId?: number | null;
    authenticationStrength?: "standard" | "strong" | "recovery"; now?: Date;
  } = {}): Promise<IssuedPlayerSession> {
    return this.db.transaction(tx=>this.issueInTransaction(tx,principalId,options));
  }

  async revokeInTransaction(tx: SqlExecutor, sessionId: string, options: {
    principalId?: string | null; now?: Date;
  } = {}): Promise<boolean> {
    if(!UUID_RE.test(sessionId)) throw new TypeError("session_id must be a UUID");
    const principalId=options.principalId ?? null;
    if(principalId!==null&&!UUID_RE.test(principalId)) throw new TypeError("principal_id must be a UUID");
    const revokedAt=options.now ?? new Date();
    if(!(revokedAt instanceof Date)||!Number.isFinite(revokedAt.getTime())) throw new RangeError("now must be a valid date");
    const result=await tx.query<{session_id:string}>(`
      UPDATE sw_auth.session SET status='revoked',revoked_at=$1
      WHERE session_id=$2 AND status IN ('active','restricted')
        AND ($3::uuid IS NULL OR principal_id=$3)
      RETURNING session_id
    `,[revokedAt,sessionId,principalId]);
    return result.rows.length>0;
  }

  async revoke(sessionId: string, options: {principalId?:string|null;now?:Date} = {}): Promise<boolean> {
    return this.db.transaction(tx=>this.revokeInTransaction(tx,sessionId,options));
  }
}
