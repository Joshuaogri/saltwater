import { HyperdriveSqlExecutor, type HyperdriveBinding, type PgClientFactory } from "./hyperdrive-database.js";
import { PlayerAuthorizationService } from "./player-authorization.js";
import { PostgresPlayerSessionVerifier, PostgresPlayerGrantProvider, PostgresPlayerAuditSink,
  PostgresPlayerSessionLifecycle } from "./player-postgres-security.js";
import { PostgresPlayerContextResolver } from "./player-context.js";
import { PlayerCommandRuntime, type PlayerApplicationFactory } from "./player-command-runtime.js";
import { PostgresPlayerActivationService } from "./player-activation.js";

export type PlayerApplicationFactoryBuilder=(database:HyperdriveSqlExecutor)=>PlayerApplicationFactory;
export interface PostgresPlayerRuntimeOptions {
  readonly policyVersion?:string;
  readonly stepUpActions?:ReadonlySet<string>;
  readonly clientFactory?:PgClientFactory;
}
export interface PostgresPlayerRuntime {
  readonly database:HyperdriveSqlExecutor;
  readonly authorization:PlayerAuthorizationService;
  readonly sessionLifecycle:PostgresPlayerSessionLifecycle;
  readonly activation:PostgresPlayerActivationService;
  readonly runtime:PlayerCommandRuntime;
}

/**
 * Composes the TypeScript PostgreSQL security/context/runtime boundary.
 * A complete domain application factory is deliberately required; this
 * function cannot silently substitute a reduced command implementation.
 */
export function createPostgresPlayerRuntime(
  binding:HyperdriveBinding,
  applications:PlayerApplicationFactory|PlayerApplicationFactoryBuilder,
  options:PostgresPlayerRuntimeOptions={}
):PostgresPlayerRuntime {
  const database=new HyperdriveSqlExecutor(binding,options.clientFactory);
  const applicationFactory=typeof applications==="function"?applications(database):applications;
  if(!applicationFactory||typeof applicationFactory.create!=="function") {
    throw new TypeError("a complete PlayerApplicationFactory is required before runtime composition");
  }
  const verifier=new PostgresPlayerSessionVerifier(database);
  const grants=new PostgresPlayerGrantProvider(database);
  const audit=new PostgresPlayerAuditSink(database);
  const authorization=new PlayerAuthorizationService(
    verifier,audit,grants,options.policyVersion??"1",options.stepUpActions??new Set()
  );
  const resolver=new PostgresPlayerContextResolver(database);
  const sessionLifecycle=new PostgresPlayerSessionLifecycle(database);
  const activation=new PostgresPlayerActivationService(database,sessionLifecycle);
  const runtime=new PlayerCommandRuntime(verifier,resolver,authorization,applicationFactory);
  return Object.freeze({database,authorization,sessionLifecycle,activation,runtime});
}
