import type { SqlTransactionalExecutor } from "./player-postgres-security.js";
import { PostgresPlayerSessionLifecycle, type IssuedPlayerSession } from "./player-postgres-security.js";
export class PlayerActivationError extends Error {
  constructor(message:string){super(message);this.name="PlayerActivationError";}
}
export interface ActivatedPlayer {
  readonly playerId:string;readonly principalId:string;readonly personId:number;
  readonly session:IssuedPlayerSession;
}
const UUID_RE=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Atomically binds an accepted recruit identity and issues its first game session. */
export class PostgresPlayerActivationService {
  private readonly sessions:PostgresPlayerSessionLifecycle;
  constructor(private readonly db:SqlTransactionalExecutor,sessions?:PostgresPlayerSessionLifecycle) {
    this.sessions=sessions??new PostgresPlayerSessionLifecycle(db);
  }
  async activate(principalId:string,playerId:string,options:{
    lifetimeMs?:number;authenticationStrength?:"standard"|"strong"|"recovery";now?:Date;
  }={}):Promise<ActivatedPlayer> {
    if(!UUID_RE.test(principalId)||!UUID_RE.test(playerId))throw new TypeError("principal_id and player_id must be UUID values");
    try {
      return await this.db.transaction(async tx=>{
        const result=await tx.query<{person_id:number}>(`SELECT sw_player.bind_accepted_identity($1,$2) AS person_id`,[principalId,playerId]);
        const personId=result.rows[0]?.person_id;
        if(personId===undefined||personId===null)throw new PlayerActivationError("identity binding returned no canonical person");
        const session=await this.sessions.issueInTransaction(tx,principalId,{
          lifetimeMs:options.lifetimeMs,activePersonId:Number(personId),
          authenticationStrength:options.authenticationStrength,now:options.now
        });
        return Object.freeze({playerId,principalId,personId:Number(personId),session});
      });
    } catch(error) {
      if(error instanceof PlayerActivationError)throw error;
      throw new PlayerActivationError("player activation failed; no identity or session changes were committed");
    }
  }
}
