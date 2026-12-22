import { PLAYER_COMMANDS } from "./player-commands.js";
import type { SqlTransactionalExecutor } from "./player-postgres-security.js";
import { RuntimeKernel, PostgresRuntimeStore } from "./runtime-kernel.js";
import { PostgresRecruitmentService } from "./player-recruitment.js";
import { PostgresPlayerChiefRenewalService } from "./player-chief-renewal.js";
import { PlayerCommandInterface, type PlayerDomainHandler } from "./player-command-interface.js";
import type { PlayerApplicationFactory } from "./player-command-runtime.js";
import type { ResolvedPlayerContext } from "./player-context.js";

const CORE_TOKENS=new Set([
  "help","status","profile","recruit","career","start","pause","resume","quit",
  "home","workspaces","workspace","back","where","bingo"
]);
export const REQUIRED_PLAYER_DOMAIN_TOKENS:readonly string[]=Object.freeze(
  PLAYER_COMMANDS.map(command=>command.token).filter(token=>!CORE_TOKENS.has(token))
);
export class IncompletePlayerApplicationError extends Error {
  readonly missing:readonly string[];
  constructor(missing:readonly string[]) {
    super(`TypeScript player application is incomplete; missing domain handlers: ${missing.join(", ")}`);
    this.name="IncompletePlayerApplicationError";this.missing=Object.freeze([...missing]);
  }
}

/**
 * Builds a per-command application over shared durable adapters. Construction
 * is refused until every non-core command token has an owning domain handler.
 */
export class PostgresPlayerApplicationFactory implements PlayerApplicationFactory {
  constructor(
    private readonly db:SqlTransactionalExecutor,
    private readonly domainHandlers:ReadonlyMap<string,PlayerDomainHandler>,
    private readonly hiddenTruthRevealer:(playerId:string)=>string|Promise<string>
  ) {
    if(!domainHandlers||typeof domainHandlers.get!=="function") throw new TypeError("domain handler registry is required");
    if(typeof hiddenTruthRevealer!=="function") throw new TypeError("hidden-truth reveal service is required");
    const missing=REQUIRED_PLAYER_DOMAIN_TOKENS.filter(token=>typeof domainHandlers.get(token)!=="function");
    if(missing.length)throw new IncompletePlayerApplicationError(missing);
  }
  create(context:ResolvedPlayerContext):PlayerCommandInterface {
    const kernel=new RuntimeKernel(new PostgresRuntimeStore(this.db));
    const recruitment=new PostgresRecruitmentService(this.db);
    const chiefRenewal=new PostgresPlayerChiefRenewalService(this.db,context.profile.playerId);
    return new PlayerCommandInterface(
      kernel,context.profile,recruitment,this.hiddenTruthRevealer,this.domainHandlers,chiefRenewal
    );
  }
}
