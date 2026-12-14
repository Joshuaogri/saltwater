import type { SqlExecutor } from "./player-postgres-security.js";

export interface PlayerProfile {
  readonly playerId: string;
  readonly displayName: string;
  readonly officerPersonId: number;
  readonly careerId: string | null;
  readonly careerStage: "not_started" | "recruit" | "serving" | "former";
}
export interface ResolvedPlayerContext {
  readonly profile: PlayerProfile;
  readonly personId: number;
}
export class PlayerContextError extends Error {
  constructor(message: string) { super(message); this.name="PlayerContextError"; }
}

/** Resolves one immutable player/person binding and its latest career episode. */
export class PostgresPlayerContextResolver {
  constructor(private readonly db: SqlExecutor) {}
  async resolve(principalId: string, activePersonId: number | null): Promise<ResolvedPlayerContext> {
    if(!Number.isInteger(activePersonId)||activePersonId===null||activePersonId<=0) {
      throw new PlayerContextError("active player person is not bound to this session");
    }
    let rows: readonly {
      player_id: string; bound_person_id: number; principal_person_id: number | null;
      display_name: string; career_id: string | null; career_stage: string | null;
      career_status: string | null; service_status: string | null;
    }[];
    try {
      const result=await this.db.query<typeof rows[number]>(`
        SELECT b.player_id,b.person_id AS bound_person_id,p.person_id AS principal_person_id,
               profile.display_name,career.career_id,career.career_stage,
               career.career_status,career.service_status
        FROM sw_player.identity_binding b
        JOIN sw_auth.principal p ON p.principal_id=b.principal_id
        JOIN sw_player.profile profile ON profile.player_id=b.player_id
        LEFT JOIN LATERAL (
          SELECT c.career_id,c.career_stage,c.career_status,personnel.service_status
          FROM sw_police.career_episode c
          JOIN sw_police.personnel personnel ON personnel.personnel_id=c.personnel_id
          WHERE c.player_id=b.player_id
          ORDER BY c.episode_no DESC,c.started_tick DESC,c.career_id
          LIMIT 1
        ) career ON TRUE
        WHERE b.principal_id=$1
      `,[principalId]);
      rows=result.rows;
    } catch {
      throw new PlayerContextError("player context could not be resolved");
    }
    if(rows.length!==1) throw new PlayerContextError("player identity binding is missing or ambiguous");
    const row=rows[0];
    if(row.bound_person_id!==activePersonId||row.principal_person_id!==row.bound_person_id) {
      throw new PlayerContextError("session and immutable player identity do not match");
    }
    if(typeof row.display_name!=="string"||!row.display_name.trim()) {
      throw new PlayerContextError("authoritative player display name is invalid");
    }
    const careerId=row.career_id===null?null:String(row.career_id);
    const careerStage=careerId===null?"not_started":
      (row.career_status==="ended"||row.service_status==="separated"?"former":row.career_stage);
    if(typeof careerStage!=="string"||!["not_started","recruit","serving","former"].includes(careerStage)) {
      throw new PlayerContextError("authoritative player profile is inconsistent");
    }
    const resolvedCareerStage=careerStage as PlayerProfile["careerStage"];
    return Object.freeze({
      profile:Object.freeze({
        playerId:String(row.player_id),displayName:row.display_name,
        officerPersonId:row.bound_person_id,careerId,careerStage:resolvedCareerStage
      }),
      personId:row.bound_person_id
    });
  }
}
