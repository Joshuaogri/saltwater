import { isExactHiddenTruthRevealTrigger } from "./player-command-parser.js";

export type PrincipalKind = "player" | "officer" | "administrator" | "operator" | "developer" | "service" | "system" | "test";
export type PrincipalStatus = "active" | "suspended" | "locked" | "disabled";
export type SessionStatus = "active" | "restricted" | "expired" | "revoked" | "terminated";
export type AuthorizationEffect = "allow" | "deny";

export interface VerifiedPlayerSession {
  readonly sessionId: string; readonly principalId: string;
  readonly principalKind: PrincipalKind; readonly principalStatus: PrincipalStatus;
  readonly sessionStatus: SessionStatus; readonly issuedAt: Date; readonly expiresAt: Date;
  readonly roles: ReadonlySet<string>; readonly activePersonId: number | null;
  readonly authenticationStrength: string; readonly policyVersion: string; readonly correlationId?: string | null;
}
export interface PlayerGrant {
  readonly action: string; readonly resourcePattern: string; readonly purpose: string;
  readonly effect: AuthorizationEffect; readonly principalId?: string | null;
  readonly principalKind?: PrincipalKind | null; readonly role?: string | null;
  readonly expiresAt?: Date | null;
}
export interface AuthorizationDecision {
  readonly allowed: boolean; readonly reason: string; readonly principalId: string | null;
  readonly sessionId: string | null; readonly action: string; readonly resource: string;
  readonly purpose: string; readonly policyVersion: string; readonly decidedAt: Date;
  readonly activePersonId: number | null;
}
export interface SecurityAuditRecord {
  readonly principalId: string | null; readonly sessionId: string | null;
  readonly action: string; readonly resource: string; readonly purpose: string;
  readonly allowed: boolean; readonly reason: string; readonly policyVersion: string;
  readonly decidedAt: Date;
}
export type MaybePromise<T> = T | Promise<T>;
export interface PlayerSessionVerifier { verify(credential: string): MaybePromise<VerifiedPlayerSession | null>; }
export interface PlayerAuditSink { append(record: SecurityAuditRecord): MaybePromise<void>; }
export interface PlayerGrantProvider {
  matching(input: {session: VerifiedPlayerSession; action: string; resource: string; purpose: string; at: Date}): MaybePromise<readonly PlayerGrant[]>;
}
export interface LegacyPlayerGrantProvider { load(at: Date): MaybePromise<readonly PlayerGrant[]>; }
export type PlayerGrantSource = readonly PlayerGrant[] | PlayerGrantProvider | LegacyPlayerGrantProvider;

const validDate = (value: Date): boolean => value instanceof Date && Number.isFinite(value.getTime());
function resourceMatches(pattern: string, resource: string): boolean {
  return pattern === resource || (pattern.endsWith("*") && resource.startsWith(pattern.slice(0, -1)));
}
function hiddenTruthResource(resource: string): boolean {
  const value = resource.trim().toLowerCase();
  return value === "hidden_truth" || value.startsWith("hidden_truth/") || value.startsWith("hidden_truth:") ||
    value === "hidden-truth" || value.startsWith("hidden-truth/") || value.startsWith("hidden-truth:");
}

/** Isolated BP42 default-deny authorization core; not yet wired into production routing. */
export class PlayerAuthorizationService {
  private readonly stepUpActions: ReadonlySet<string>;
  constructor(
    private readonly verifier: PlayerSessionVerifier,
    private readonly audit: PlayerAuditSink,
    private readonly grants: PlayerGrantSource = [],
    private readonly policyVersion = "1",
    stepUpActions: ReadonlySet<string> = new Set()
  ) {
    if ([...stepUpActions].some(x => typeof x !== "string" || !x.trim())) throw new TypeError("step-up actions must be non-empty");
    this.stepUpActions = new Set([...stepUpActions].map(x => x.trim()));
  }

  async decide(input: {
    credential: string; action: string; resource: string; purpose: string; now?: Date;
    revealTrigger?: string | null; expectedPrincipalId?: string | null;
    expectedPrincipalKind?: PrincipalKind | null;
  }): Promise<AuthorizationDecision> {
    const at = input.now ?? new Date();
    let session: VerifiedPlayerSession | null = null;
    let verifierUnavailable = false;
    try { session = input.credential ? await this.verifier.verify(input.credential) : null; }
    catch { verifierUnavailable = true; }

    let allowed = false;
    let reason = verifierUnavailable ? "session_verifier_unavailable" : "default_deny";
    if (!input.action || !input.resource || !input.purpose) reason = "incomplete_request";
    else if (!session) reason = verifierUnavailable ? "session_verifier_unavailable" : "invalid_or_unverifiable_session";
    else if (input.expectedPrincipalId != null && session.principalId !== input.expectedPrincipalId) reason = "principal_mismatch";
    else if (input.expectedPrincipalKind != null && session.principalKind !== input.expectedPrincipalKind) reason = "principal_kind_mismatch";
    else if (session.principalStatus !== "active") reason = "principal_not_active";
    else if (session.sessionStatus !== "active") reason = "session_not_active";
    else if (!validDate(at) || !validDate(session.issuedAt) || !validDate(session.expiresAt)) reason = "invalid_security_time";
    else if (at.getTime() < session.issuedAt.getTime() || at.getTime() >= session.expiresAt.getTime()) reason = "session_outside_validity_window";
    else if (this.stepUpActions.has(input.action) && session.authenticationStrength !== "strong") reason = "step_up_authentication_required";
    else if (hiddenTruthResource(input.resource) && input.action !== "reveal_hidden_truth") reason = "hidden_truth_requires_exact_player_trigger";
    else if (input.action === "reveal_hidden_truth" &&
      (session.principalKind !== "player" || !isExactHiddenTruthRevealTrigger(input.revealTrigger))) {
      reason = "hidden_truth_requires_exact_player_trigger";
    } else {
      let effective: readonly PlayerGrant[] | null = null;
      try {
        const source = this.grants as PlayerGrantProvider & LegacyPlayerGrantProvider;
        if (typeof source.matching === "function") effective = await source.matching({session, action:input.action, resource:input.resource, purpose:input.purpose, at});
        else if (typeof source.load === "function") effective = await source.load(at);
        else effective = this.grants as readonly PlayerGrant[];
        if (!Array.isArray(effective)) throw new TypeError("grant provider returned an invalid collection");
      } catch { reason = "policy_provider_unavailable"; }
      if (effective !== null) {
        try {
          const matches = effective.filter(g =>
            g.action === input.action && resourceMatches(g.resourcePattern, input.resource) &&
            g.purpose === input.purpose &&
            (g.expiresAt == null || (validDate(g.expiresAt) && at.getTime() < g.expiresAt.getTime())) &&
            (g.principalId == null || g.principalId === session.principalId) &&
            (g.principalKind == null || g.principalKind === session.principalKind) &&
            (g.role == null || session.roles.has(g.role))
          );
          if (matches.some(g => g.effect === "deny")) reason = "explicit_deny";
          else if (matches.some(g => g.effect === "allow")) { allowed = true; reason = "explicit_allow"; }
          else reason = "no_matching_grant";
        } catch { reason = "policy_provider_unavailable"; }
      }
    }

    const decision: AuthorizationDecision = Object.freeze({
      allowed, reason, principalId:session?.principalId ?? null, sessionId:session?.sessionId ?? null,
      action:input.action, resource:input.resource, purpose:input.purpose,
      policyVersion:session?.policyVersion ?? this.policyVersion, decidedAt:at,
      activePersonId:session?.activePersonId ?? null
    });
    try {
      await this.audit.append(Object.freeze({
        principalId:decision.principalId, sessionId:decision.sessionId, action:decision.action,
        resource:decision.resource, purpose:decision.purpose, allowed:decision.allowed,
        reason:decision.reason, policyVersion:decision.policyVersion, decidedAt:decision.decidedAt
      }));
    } catch { return Object.freeze({...decision, allowed:false, reason:"audit_unavailable"}); }
    return decision;
  }

  async filterFields(
    credential: string,
    values: Readonly<Record<string, unknown>>,
    scope: {action: string; resource: string; purpose: string; now?: Date}
  ): Promise<Record<string, unknown>> {
    if (values === null || typeof values !== "object" || Array.isArray(values) ||
        typeof scope.resource !== "string" || !scope.resource.trim()) {
      throw new TypeError("field projection requires a mapping and resource scope");
    }
    const visible: Record<string, unknown> = {};
    for (const [name, value] of Object.entries(values)) {
      if (!/^[A-Za-z][A-Za-z0-9_]{0,63}$/.test(name)) throw new TypeError("field names must be canonical identifiers");
      const decision = await this.decide({credential, action:scope.action, resource:`${scope.resource}/field/${name}`, purpose:scope.purpose, now:scope.now});
      if (decision.allowed) visible[name] = value;
    }
    return visible;
  }

  async requireFields(
    credential: string,
    fieldNames: readonly string[],
    scope: {action: string; resource: string; purpose: string; now?: Date}
  ): Promise<readonly string[]> {
    if (!Array.isArray(fieldNames) || fieldNames.length === 0) throw new TypeError("an explicit non-empty field list is required");
    const allowed: string[] = [];
    for (const name of fieldNames) {
      if (typeof name !== "string" || !/^[A-Za-z][A-Za-z0-9_]{0,63}$/.test(name)) {
        throw new TypeError("field names must be canonical identifiers");
      }
      const decision = await this.decide({credential, action:scope.action, resource:`${scope.resource}/field/${name}`, purpose:scope.purpose, now:scope.now});
      if (!decision.allowed) throw new Error(`BP42 denied field access: ${name}`);
      allowed.push(name);
    }
    return Object.freeze(allowed);
  }
}
