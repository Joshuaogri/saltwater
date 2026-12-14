import type { PlayerSessionVerifier, PlayerAuthorizationService, PrincipalKind } from "./player-authorization.js";
import { AuthorizedPlayerCommandGateway, type PlayerCommandExecutor, type PlayerCommandResult } from "./player-command-gateway.js";
import type { ResolvedPlayerContext } from "./player-context.js";

export interface PlayerContextResolver {
  resolve(principalId: string, activePersonId: number | null): Promise<ResolvedPlayerContext>;
}
export interface PlayerApplicationFactory {
  create(context: ResolvedPlayerContext): PlayerCommandExecutor | Promise<PlayerCommandExecutor>;
}
export class PlayerRuntimeContextError extends Error {
  constructor(message: string) { super(message); this.name="PlayerRuntimeContextError"; }
}
const accessDenied=():PlayerCommandResult=>Object.freeze({ok:false,message:"Access denied."});
const unavailable=():PlayerCommandResult=>Object.freeze({ok:false,message:"Command unavailable."});

/** Composition boundary mirroring the Python PostgresPlayerCommandRuntime. */
export class PlayerCommandRuntime {
  constructor(
    private readonly verifier: PlayerSessionVerifier,
    private readonly resolver: PlayerContextResolver,
    private readonly authorization: PlayerAuthorizationService,
    private readonly applications: PlayerApplicationFactory,
    private readonly options: {allowTestPrincipals?:boolean} = {}
  ) {
    if(typeof verifier?.verify!=="function") throw new TypeError("verifier must provide verify(credential)");
    if(typeof resolver?.resolve!=="function") throw new TypeError("context resolver must provide resolve");
    if(typeof applications?.create!=="function") throw new TypeError("application factory must provide create(context)");
    if(options.allowTestPrincipals!==undefined&&typeof options.allowTestPrincipals!=="boolean") {
      throw new TypeError("allowTestPrincipals must be a boolean");
    }
  }

  async execute(credential: string, commandText: string): Promise<PlayerCommandResult> {
    if(typeof credential!=="string"||!credential) return accessDenied();
    try {
      const session=await this.verifier.verify(credential);
      const allowTest=this.options.allowTestPrincipals===true;
      if(!session||!(session.principalKind==="player"||(allowTest&&session.principalKind==="test" as PrincipalKind))) {
        return accessDenied();
      }
      const context=await this.resolver.resolve(session.principalId,session.activePersonId);
      const commands=await this.applications.create(context);
      const gateway=new AuthorizedPlayerCommandGateway(commands,this.authorization,session.principalId);
      // Gateway authorization re-verifies the credential for every scoped decision.
      return await gateway.execute(credential,commandText);
    } catch(error) {
      if(error instanceof PlayerRuntimeContextError || (error instanceof Error&&error.name==="PlayerContextError")) {
        return accessDenied();
      }
      return unavailable();
    }
  }
}
