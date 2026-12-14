import type { SqlTransactionalExecutor } from "./player-postgres-security.js";
import { INTERVIEW_METRICS, SERVICE_YEAR_FALLBACK } from "./chief-selection.js";

export class ChiefSelectionCycleError extends Error {
  constructor(message:string){super(message);this.name="ChiefSelectionCycleError";}
}
export interface ChiefServiceYearReading {
  readonly personnelId:string;readonly serviceState:string;readonly status:string;readonly reason?:string;
  readonly projection?:{readonly retirementDue:boolean;readonly completedServiceYears:number|null}|null;
}
export interface ChiefServiceYearReader { read(personnelId:string,tick:number):ChiefServiceYearReading|Promise<ChiefServiceYearReading>; }
export interface ChiefRuntimeClock { status():{worldTick:number}|Promise<{worldTick:number}>; }
export interface FrozenChiefCandidate {
  readonly personnel_id:string;readonly service_number:string;readonly rank_order:number;readonly service_year:number;
}
export interface CurrentChiefSelectionCycle {
  readonly cycleId:string;readonly shortlist:readonly FrozenChiefCandidate[];
  readonly selectionRoute:"service_year_interview"|"highest_rank_below_30_years";
}
const SERVING_STATES=new Set(["active","probationary","leave","notice"]);
const NON_SERVING_STATES=new Set(["suspended","secondment_out","secondment_in","separated","retired","deceased","rescinded"]);
const UUID_RE=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function uuidBytes(value:string):Uint8Array {
  return new Uint8Array(value.replace(/-/g,"").match(/.{2}/g)!.map(part=>parseInt(part,16)));
}
function formatUuid(bytes:Uint8Array):string {
  const hex=[...bytes].map(value=>value.toString(16).padStart(2,"0")).join("");
  return `${hex.slice(0,8)}-${hex.slice(8,12)}-${hex.slice(12,16)}-${hex.slice(16,20)}-${hex.slice(20)}`;
}
async function uuid5Url(name:string):Promise<string> {
  const namespace=uuidBytes("6ba7b811-9dad-11d1-80b4-00c04fd430c8");
  const text=new TextEncoder().encode(name);
  const input=new Uint8Array(namespace.length+text.length);input.set(namespace);input.set(text,namespace.length);
  const digest=new Uint8Array(await crypto.subtle.digest("SHA-1",input)).slice(0,16);
  digest[6]=(digest[6]&0x0f)|0x50;digest[8]=(digest[8]&0x3f)|0x80;
  return formatUuid(digest);
}
function parseShortlist(value:unknown):readonly FrozenChiefCandidate[] {
  const parsed=typeof value==="string"?JSON.parse(value):value;
  if(!Array.isArray(parsed))throw new ChiefSelectionCycleError("Chief shortlist record is invalid");
  return Object.freeze(parsed.map(row=>{
    if(!row||typeof row!=="object"||typeof row.personnel_id!=="string"||
      typeof row.service_number!=="string"||!Number.isInteger(row.rank_order)||!Number.isInteger(row.service_year)) {
      throw new ChiefSelectionCycleError("Chief shortlist record is invalid");
    }
    return Object.freeze({personnel_id:row.personnel_id,service_number:row.service_number,
      rank_order:row.rank_order,service_year:row.service_year});
  }));
}

/** BP05 succession cycle and interview adapter; BP07 remains the sole service-year authority. */
export class PostgresChiefSelectionCycleService {
  constructor(
    private readonly db:SqlTransactionalExecutor,
    private readonly serviceYearReader:ChiefServiceYearReader,
    private readonly runtime:ChiefRuntimeClock,
    private readonly assessorRef:string
  ) {
    if(typeof serviceYearReader?.read!=="function")throw new TypeError("service-year reader must provide read");
    if(typeof runtime?.status!=="function")throw new TypeError("runtime must provide status");
    if(typeof assessorRef!=="string"||!assessorRef.trim())throw new TypeError("assessor_ref is required");
  }

  async openForCurrentOutgoingTerm():Promise<string> {
    const tick=(await this.runtime.status()).worldTick;
    if(!Number.isInteger(tick)||tick<0)throw new ChiefSelectionCycleError("committed world tick is invalid");
    try {
      return await this.db.transaction(async tx=>{
        const terms=await tx.query<{term_id:string;ends_at_tick_exclusive:number;cycle_id:string|null;opened_tick:number|null;terminal_kind:string}>(`
          SELECT t.term_id,t.ends_at_tick_exclusive,c.cycle_id,c.opened_tick,
            CASE WHEN EXISTS (
              SELECT 1 FROM sw_police.chief_term_event e WHERE e.term_id=t.term_id
                AND e.effective_tick=t.ends_at_tick_exclusive-1 AND e.event_kind='renewal_rejected'
            ) THEN 'renewal_rejected' ELSE 'term_ended_retirement' END
          FROM sw_police.chief_term t
          LEFT JOIN sw_police.chief_selection_cycle c ON c.outgoing_term_id=t.term_id
          WHERE t.ends_at_tick_exclusive=$1 AND (
            EXISTS (SELECT 1 FROM sw_police.chief_term_event e WHERE e.term_id=t.term_id
              AND e.effective_tick=t.ends_at_tick_exclusive-1 AND e.event_kind='renewal_rejected')
            OR EXISTS (SELECT 1 FROM sw_police.chief_term_event e WHERE e.term_id=t.term_id
              AND e.effective_tick=t.ends_at_tick_exclusive AND e.event_kind='term_ended_retirement')
          ) ORDER BY t.term_id
        `,[tick]);
        if(terms.rows.length!==1)throw new ChiefSelectionCycleError("There must be exactly one outgoing Chief term rejected or retired at this tick.");
        const term=terms.rows[0];
        if(Number(term.ends_at_tick_exclusive)!==tick)throw new ChiefSelectionCycleError("Chief succession cycle is not at the outgoing term exclusive boundary.");
        if(term.cycle_id!==null) {
          if(Number(term.opened_tick)!==tick)throw new ChiefSelectionCycleError("An earlier Chief selection cycle already exists for this term.");
          return String(term.cycle_id);
        }
        const candidates=await tx.query<{personnel_id:string;service_number:string;rank_order:number}>(`
          SELECT DISTINCT ra.personnel_id,sn.service_number,rd.rank_order
          FROM sw_police.career_rank_assignment ra
          JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
          JOIN sw_police.personnel_service_engagement se
            ON se.personnel_id=ra.personnel_id AND se.personnel_category='sworn_officer'
           AND se.is_primary AND se.effective_from_tick<=$1
           AND (se.effective_to_tick IS NULL OR se.effective_to_tick>$2)
          JOIN sw_police.career_episode ce ON ce.career_id=ra.career_id AND ce.personnel_id=ra.personnel_id
          JOIN LATERAL (
            SELECT h.service_number,h.event_kind FROM sw_police.service_number_history h
            WHERE h.personnel_id=ra.personnel_id AND h.effective_tick<=$3
            ORDER BY h.effective_tick DESC,h.service_number_event_id DESC LIMIT 1
          ) sn ON sn.event_kind IN ('issued','changed')
          WHERE ra.assignment_type='substantive' AND ra.effective_from_tick<=$4
            AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>$5)
            AND ce.career_status='active' AND ce.started_tick<=$6
            AND NOT EXISTS (SELECT 1 FROM sw_police.chief_term capped
              WHERE capped.personnel_id=ra.personnel_id GROUP BY capped.personnel_id HAVING count(*)>=2)
          ORDER BY ra.personnel_id
        `,[tick,tick,tick,tick,tick,tick]);
        const records:FrozenChiefCandidate[]=[];
        const seenPersonnel=new Set<string>();
        for(const row of candidates.rows) {
          const personnelId=String(row.personnel_id);
          if(!UUID_RE.test(personnelId)||seenPersonnel.has(personnelId)) throw new ChiefSelectionCycleError("Chief candidate personnel IDs must be valid and unique.");
          seenPersonnel.add(personnelId);
          const reading=await this.serviceYearReader.read(personnelId,tick);
          if(reading.personnelId!==String(row.personnel_id))throw new ChiefSelectionCycleError("BP07 service reading identity mismatch.");
          if(NON_SERVING_STATES.has(reading.serviceState))continue;
          if(!SERVING_STATES.has(reading.serviceState))throw new ChiefSelectionCycleError("BP07 service state is unresolved.");
          if(reading.status!=="resolved"||!reading.projection)throw new ChiefSelectionCycleError(`BP07 service-year history for serving officer ${row.personnel_id} is unresolved.`);
          if(reading.projection.retirementDue)continue;
          const completed=reading.projection.completedServiceYears;
          if(!Number.isInteger(completed))throw new ChiefSelectionCycleError(`BP07 service-year history for ${row.personnel_id} is unresolved.`);
          const serviceYear=completed!+1;
          if(serviceYear<1||serviceYear>35)throw new ChiefSelectionCycleError("BP07 returned a service year outside the valid range.");
          if(typeof row.service_number!=="string"||!row.service_number.trim()||!Number.isInteger(row.rank_order)||row.rank_order<1||row.rank_order>9) {
            throw new ChiefSelectionCycleError("Authoritative Chief candidate rank or service number is invalid.");
          }
          records.push(Object.freeze({personnel_id:personnelId,service_number:row.service_number,
            rank_order:Number(row.rank_order),service_year:serviceYear}));
        }
        if(!records.length)throw new ChiefSelectionCycleError("No eligible serving sworn officers are available for Chief succession.");
        const cohort=SERVICE_YEAR_FALLBACK.find(year=>records.some(row=>row.service_year===year))??null;
        let shortlist:FrozenChiefCandidate[],route:"service_year_interview"|"highest_rank_below_30_years";
        if(cohort!==null) {
          shortlist=records.filter(row=>row.service_year===cohort)
            .sort((a,b)=>b.rank_order-a.rank_order||(a.personnel_id<b.personnel_id?-1:a.personnel_id>b.personnel_id?1:0)).slice(0,3);
          route="service_year_interview";
        } else {
          shortlist=[...records].sort((a,b)=>b.rank_order-a.rank_order||(a.personnel_id<b.personnel_id?-1:a.personnel_id>b.personnel_id?1:0)).slice(0,1);
          route="highest_rank_below_30_years";
        }
        const sourceRef=`bp05:chief-selection-cycle:${term.term_id}`;
        const cycleId=await uuid5Url(sourceRef);
        const inserted=await tx.query<{cycle_id:string}>(`
          SELECT sw_police.record_chief_selection_cycle($1,$2,$3,$4,$5::jsonb,$6) AS cycle_id
        `,[cycleId,term.term_id,route,cohort,JSON.stringify(shortlist),sourceRef]);
        const result=inserted.rows[0]?.cycle_id;
        if(!result)throw new ChiefSelectionCycleError("Chief succession cycle returned no identifier.");
        return String(result);
      });
    } catch(error) {
      if(error instanceof ChiefSelectionCycleError)throw error;
      throw new ChiefSelectionCycleError("Chief succession cycle could not be opened; no shortlist was recorded.");
    }
  }

  async currentCycle():Promise<CurrentChiefSelectionCycle|null> {
    const tick=(await this.runtime.status()).worldTick;
    const result=await this.db.query<{cycle_id:string;shortlist:unknown;selection_route:string}>(`
      SELECT cycle_id,shortlist,selection_route FROM sw_police.chief_selection_cycle
      WHERE opened_tick=$1 ORDER BY created_at DESC,cycle_id
    `,[tick]);
    if(result.rows.length>1)throw new ChiefSelectionCycleError("More than one Chief selection cycle is open at this tick.");
    if(!result.rows.length)return null;
    const row=result.rows[0];
    if(row.selection_route!=="service_year_interview"&&row.selection_route!=="highest_rank_below_30_years") {
      throw new ChiefSelectionCycleError("Chief selection route is invalid.");
    }
    return Object.freeze({cycleId:String(row.cycle_id),shortlist:parseShortlist(row.shortlist),selectionRoute:row.selection_route});
  }

  async recordInterview(personnelId:string,scores:readonly number[]):Promise<string> {
    if(!UUID_RE.test(personnelId))throw new TypeError("personnel_id must be a UUID");
    if(scores.length!==INTERVIEW_METRICS.length)throw new TypeError("exactly six interview scores are required");
    if(scores.some(score=>!Number.isInteger(score)||score<0||score>100))throw new TypeError("each interview score must be a whole number from 0 to 100");
    const current=await this.currentCycle();
    if(!current)throw new ChiefSelectionCycleError("No Chief selection cycle is open at the current tick.");
    if(!current.shortlist.some(row=>row.personnel_id===personnelId))throw new ChiefSelectionCycleError("That officer is not on the frozen Chief shortlist.");
    const metrics=Object.fromEntries(INTERVIEW_METRICS.map((name,index)=>[name,scores[index]]));
    const sourceRef=`bp05:chief-interview:${current.cycleId}:${personnelId}:${this.assessorRef}`;
    const assessmentId=await uuid5Url(sourceRef);
    try {
      const result=await this.db.query<{assessment_id:string}>(`
        SELECT sw_police.record_chief_interview_assessment($1,$2,$3,$4,$5::jsonb,$6) AS assessment_id
      `,[assessmentId,current.cycleId,personnelId,this.assessorRef,JSON.stringify(metrics),sourceRef]);
      const id=result.rows[0]?.assessment_id;
      if(!id)throw new Error("assessment insert returned no identifier");
      return String(id);
    } catch { throw new ChiefSelectionCycleError("Interview assessment was not recorded; check the scores and retry."); }
  }

  async renderCurrentCycle():Promise<string> {
    const current=await this.currentCycle();
    if(!current)return "No Chief succession selection cycle is open at the current tick.";
    const lines=[`Chief selection cycle: ${current.cycleId}`,"Frozen shortlist:"];
    for(const row of current.shortlist)lines.push(`${row.personnel_id} | service ${row.service_number} | substantive rank order ${row.rank_order} | service year ${row.service_year}`);
    if(current.selectionRoute==="highest_rank_below_30_years")lines.push("Below-30 fallback: no interview scoring is required. Use: chief appoint");
    else {
      lines.push("Interview each shortlisted officer with: chief interview <personnel-id> <six scores from 0 to 100>");
      lines.push("When every shortlisted officer has an interview, use: chief appoint");
    }
    return lines.join("\n");
  }
}

export function createChiefSelectionDomainHandler(
  service:PostgresChiefSelectionCycleService
): (args:readonly string[],context:import("./player-command-interface.js").PlayerCommandInterface)=>Promise<{
  readonly ok:boolean;readonly message:string;
}> {
  return async(args,context)=>{
    const action=args[0]??"";
    try {
      if(action==="selection") {
        await context.bp05RequireSelectionRead();
        await service.openForCurrentOutgoingTerm();
        const current=await service.currentCycle();
        if(current) for(const row of current.shortlist) {
          await context.bp42Require("bp05.chief.selection.candidate.read",`personnel:${row.personnel_id}`,"chief_succession");
        }
        return Object.freeze({ok:true,message:await service.renderCurrentCycle()});
      }
      if(action==="interview") {
        const personnelId=args[1];
        if(!personnelId) return Object.freeze({ok:false,message:"A shortlisted personnel ID is required."});
        const scores=args.slice(2).map(value=>Number(value));
        await context.bp05RequireSelectionRead();
        const current=await service.currentCycle();
        if(current) for(const row of current.shortlist) {
          await context.bp42Require("bp05.chief.selection.candidate.read",`personnel:${row.personnel_id}`,"chief_succession");
        }
        await context.bp42Require("bp05.chief.selection.assess","chief-selection:current","chief_succession_assessment");
        await context.bp42Require("bp05.chief.selection.candidate.read",`personnel:${personnelId}`,"chief_succession_assessment");
        const assessmentId=await service.recordInterview(personnelId,scores);
        return Object.freeze({ok:true,message:`Interview assessment ${assessmentId} recorded.\n${await service.renderCurrentCycle()}`});
      }
      return Object.freeze({ok:false,message:"Chief appointment service is not connected."});
    } catch(error) {
      return Object.freeze({ok:false,message:error instanceof Error?error.message:"Chief succession command unavailable."});
    }
  };
}
