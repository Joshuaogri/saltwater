export const INTERVIEW_METRICS=Object.freeze([
  "leadership_and_command","operational_performance","integrity_and_professional_conduct",
  "decision_making","staff_development_and_welfare","strategic_and_administrative_performance"
] as const);
export const SERVICE_YEAR_FALLBACK=Object.freeze([35,34,33,32,31,30]);
export const MAX_INTERVIEW_CANDIDATES=3;
export class ChiefSelectionError extends Error {
  constructor(message:string){super(message);this.name="ChiefSelectionError";}
}
export interface ChiefCandidate {
  readonly personnelId:string;readonly serviceNumber:string;readonly serviceYear:number;
  readonly rankOrder:number;readonly interviewMetrics?:Readonly<Record<string,number>>|null;
  readonly serving?:boolean;
}
export interface ChiefSelection {
  readonly selectedPersonnelId:string;readonly selectedServiceNumber:string;readonly selectedServiceYear:number;
  readonly selectionRoute:"service_year_interview"|"highest_rank_below_30_years";
  readonly cohortYear:number|null;readonly shortlistPersonnelIds:readonly string[];
  readonly interviewScores:readonly (readonly [string,number])[];
}
function metricsFor(candidate:ChiefCandidate):Readonly<Record<string,number>> {
  const metrics=candidate.interviewMetrics;
  if(!metrics||typeof metrics!=="object"||Array.isArray(metrics)) {
    throw new ChiefSelectionError(`${candidate.personnelId}: shortlisted candidate has no interview assessment`);
  }
  const keys=Object.keys(metrics);
  const missing=INTERVIEW_METRICS.filter(key=>!keys.includes(key));
  const extra=keys.filter(key=>!(INTERVIEW_METRICS as readonly string[]).includes(key));
  if(missing.length||extra.length) {
    throw new ChiefSelectionError(`${candidate.personnelId}: interviewMetrics must contain exactly ${INTERVIEW_METRICS.join(", ")}`);
  }
  for(const name of INTERVIEW_METRICS) {
    const value=metrics[name];
    if(typeof value!=="number"||!Number.isFinite(value)||value<0||value>100) {
      throw new ChiefSelectionError(`${candidate.personnelId}: interviewMetrics.${name} must be between 0 and 100`);
    }
  }
  return metrics;
}
function mean(metrics:Readonly<Record<string,number>>):number {
  return INTERVIEW_METRICS.reduce((sum,name)=>sum+metrics[name],0)/INTERVIEW_METRICS.length;
}
function lexical(a:string,b:string):number{return a<b?-1:a>b?1:0;}

/** Pure deterministic BP05 NPC Chief selection; it never appoints or mutates records. */
export function selectChief(candidates:readonly ChiefCandidate[]):ChiefSelection {
  if(!candidates.length)throw new ChiefSelectionError("no serving officers were supplied");
  const seen=new Set<string>();
  const serving:ChiefCandidate[]=[];
  for(const candidate of candidates) {
    if(!candidate.personnelId||seen.has(candidate.personnelId))throw new ChiefSelectionError("personnel IDs must be non-empty and unique");
    seen.add(candidate.personnelId);
    if(!Number.isInteger(candidate.serviceYear)||candidate.serviceYear<1||candidate.serviceYear>35) {
      throw new ChiefSelectionError(`${candidate.personnelId}: service_year must be between 1 and 35`);
    }
    if(!Number.isInteger(candidate.rankOrder)||candidate.rankOrder<1||candidate.rankOrder>9) {
      throw new ChiefSelectionError(`${candidate.personnelId}: rank_order must be between 1 and 9`);
    }
    if(candidate.serving!==false)serving.push(candidate);
  }
  if(!serving.length)throw new ChiefSelectionError("no serving officers were supplied");
  for(const cohort of SERVICE_YEAR_FALLBACK) {
    const eligible=serving.filter(person=>person.serviceYear===cohort);
    if(!eligible.length)continue;
    const shortlist=[...eligible].sort((a,b)=>b.rankOrder-a.rankOrder||lexical(a.personnelId,b.personnelId)).slice(0,MAX_INTERVIEW_CANDIDATES);
    const interviewed=shortlist.map(person=>{
      const metrics=metricsFor(person);
      return {person,score:mean(metrics)};
    }).sort((a,b)=>b.score-a.score||b.person.rankOrder-a.person.rankOrder||lexical(a.person.personnelId,b.person.personnelId));
    const winner=interviewed[0];
    return Object.freeze({
      selectedPersonnelId:winner.person.personnelId,selectedServiceNumber:winner.person.serviceNumber,
      selectedServiceYear:winner.person.serviceYear,selectionRoute:"service_year_interview",
      cohortYear:cohort,shortlistPersonnelIds:Object.freeze(shortlist.map(person=>person.personnelId)),
      interviewScores:Object.freeze(interviewed.map(item=>Object.freeze([item.person.personnelId,item.score] as const)))
    });
  }
  const fallback=[...serving].sort((a,b)=>b.rankOrder-a.rankOrder||lexical(a.personnelId,b.personnelId))[0];
  return Object.freeze({
    selectedPersonnelId:fallback.personnelId,selectedServiceNumber:fallback.serviceNumber,
    selectedServiceYear:fallback.serviceYear,selectionRoute:"highest_rank_below_30_years",
    cohortYear:null,shortlistPersonnelIds:Object.freeze([fallback.personnelId]),interviewScores:Object.freeze([])
  });
}
