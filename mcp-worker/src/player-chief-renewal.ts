import type { SqlExecutor } from "./player-postgres-security.js";
export class ChiefRenewalDecisionError extends Error {
  constructor(message:string){super(message);this.name="ChiefRenewalDecisionError";}
}
export interface PendingChiefRenewal { readonly termId:string; readonly dueTick:number; readonly offerReason:string; }
const UUID_RE=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export class PostgresPlayerChiefRenewalService {
  private readonly playerId:string;
  constructor(private readonly db:SqlExecutor,playerId:string) {
    if(typeof playerId!=="string"||!UUID_RE.test(playerId)) throw new TypeError("player_id must be a canonical UUID");
    this.playerId=playerId;
  }
  async pendingOffer():Promise<PendingChiefRenewal|null> {
    let rows;
    try {
      const result=await this.db.query<{term_id:string;due_tick:number;offer_reason:string}>(
        `SELECT term_id,due_tick,offer_reason FROM sw_police.player_chief_renewal_offer($1)`,[this.playerId]);
      rows=result.rows;
    } catch { throw new ChiefRenewalDecisionError("Chief renewal offer could not be read"); }
    if(rows.length>1) throw new ChiefRenewalDecisionError("More than one active Chief renewal offer is bound to this player");
    if(!rows.length)return null;
    const row=rows[0];
    return Object.freeze({termId:String(row.term_id),dueTick:Number(row.due_tick),offerReason:String(row.offer_reason)});
  }
  async respond(decision:string):Promise<number> {
    if(decision!=="accept"&&decision!=="reject") throw new TypeError("decision must be accept or reject");
    let eventId:number;
    try {
      const result=await this.db.query<{event_id:number}>(`SELECT sw_police.respond_to_player_chief_renewal($1,$2) AS event_id`,[this.playerId,decision]);
      const value=result.rows[0]?.event_id;
      if(value===undefined||value===null)throw new Error("renewal response returned no event ID");
      eventId=Number(value);
    } catch(error) {
      const message=error instanceof Error?error.message:"";
      if(message.includes("no current Chief renewal offer")) throw new ChiefRenewalDecisionError("There is no Chief renewal offer pending for your character.");
      if(message.includes("no active authenticated personnel binding")) throw new ChiefRenewalDecisionError("Your character is not the incumbent Chief.");
      throw new ChiefRenewalDecisionError("The renewal decision was not recorded; the offer remains available for retry.");
    }
    return eventId;
  }
}
