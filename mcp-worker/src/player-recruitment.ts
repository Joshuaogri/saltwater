import type { SqlExecutor } from "./player-postgres-security.js";
import type { RecruitmentPort, RecruitmentStatus } from "./player-command-interface.js";

export class RecruitmentError extends Error {
  constructor(message:string){super(message);this.name="RecruitmentError";}
}
export interface RecruitStatus {
  readonly playerId:string;readonly intakeId:string;readonly intakeStatus:string;readonly requestedTick:number;
  readonly careerId:string|null;readonly careerStage:string|null;readonly careerStatus:string|null;
  readonly startedTick:number|null;readonly personId:number|null;readonly serviceNumber:string|null;
  readonly serviceStanding:string|null;readonly serviceStatus:string|null;readonly supervisorPersonId:number|null;
}
const UUID_RE=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function validUuid(value:string):boolean{return UUID_RE.test(value);}
function nonblank(value:string):boolean{return typeof value==="string"&&!!value.trim();}

/** Async PostgreSQL recruitment adapter; SQL functions own the business invariants. */
export class PostgresRecruitmentService implements RecruitmentPort {
  constructor(private readonly db:SqlExecutor){}
  async requestIntake(playerId:string,displayName:string,idempotencyKey:string):Promise<string> {
    if(!validUuid(playerId))throw new TypeError("player_id must be a UUID");
    if(!nonblank(displayName))throw new TypeError("display_name is required");
    if(!nonblank(idempotencyKey)||idempotencyKey.trim().length<8)throw new TypeError("idempotency_key must contain at least 8 characters");
    let result;
    try {
      result=await this.db.query<{intake_id:string}>(`SELECT sw_police.request_recruit_intake($1,$2,$3) AS intake_id`,
        [playerId,displayName.trim(),idempotencyKey]);
    } catch { throw new RecruitmentError("recruit intake request failed"); }
    const id=result.rows[0]?.intake_id;
    if(!id)throw new RecruitmentError("intake request returned no identifier");
    return String(id);
  }

  async acceptIntake(input:{
    intakeId:string;supervisorPersonId:number;appointmentSource:string;idempotencyKey:string;
    authorisedByPrincipalId:string;givenName?:string|null;middleName?:string|null;familyName?:string|null;
  }):Promise<string> {
    if(!validUuid(input.intakeId)||!validUuid(input.authorisedByPrincipalId))throw new TypeError("intake and approver identifiers must be UUIDs");
    if(!Number.isInteger(input.supervisorPersonId)||input.supervisorPersonId<=0)throw new TypeError("a valid supervisor person ID is required");
    if(!nonblank(input.appointmentSource))throw new TypeError("appointment source is required");
    if(!nonblank(input.idempotencyKey)||input.idempotencyKey.trim().length<8)throw new TypeError("idempotency_key must contain at least 8 characters");
    const optional=(value:string|null|undefined)=>nonblank(value??"")?value!.trim():null;
    let result;
    try {
      result=await this.db.query<{career_id:string}>(`
        SELECT sw_police.accept_recruit_intake($1,$2,$3,$4,$5,$6,$7,$8) AS career_id
      `,[input.intakeId,input.supervisorPersonId,input.appointmentSource.trim(),input.idempotencyKey,
        input.authorisedByPrincipalId,optional(input.givenName),optional(input.middleName),optional(input.familyName)]);
    } catch { throw new RecruitmentError("recruit appointment failed"); }
    const id=result.rows[0]?.career_id;
    if(!id)throw new RecruitmentError("appointment returned no career identifier");
    return String(id);
  }

  async status(playerId:string):Promise<readonly RecruitmentStatus[]> {
    if(!validUuid(playerId))throw new TypeError("player_id must be a UUID");
    let result;
    try {
      result=await this.db.query<{
        player_id:string;intake_id:string;intake_status:string;requested_tick:number;
        career_id:string|null;career_stage:string|null;career_status:string|null;started_tick:number|null;
        person_id:number|null;service_number:string|null;service_standing:string|null;
        service_status:string|null;supervisor_person_id:number|null;
      }>(`
        SELECT player_id,intake_id,intake_status,requested_tick,career_id,career_stage,career_status,
               started_tick,person_id,service_number,service_standing,service_status,supervisor_person_id
        FROM sw_police.player_career_status WHERE player_id=$1 ORDER BY requested_tick,intake_id
      `,[playerId]);
    } catch { throw new RecruitmentError("career status lookup failed"); }
    return Object.freeze(result.rows.map(row=>Object.freeze({
      playerId:row.player_id,intakeId:row.intake_id,intakeStatus:row.intake_status,
      requestedTick:Number(row.requested_tick),careerId:row.career_id,careerStage:row.career_stage,
      careerStatus:row.career_status,startedTick:row.started_tick===null?null:Number(row.started_tick),
      personId:row.person_id,serviceNumber:row.service_number,serviceStanding:row.service_standing,
      serviceStatus:row.service_status,supervisorPersonId:row.supervisor_person_id
    })));
  }
}
