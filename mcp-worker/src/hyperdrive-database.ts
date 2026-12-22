import { Client } from "pg";
import type { SqlExecutor, SqlTransactionalExecutor, SqlQueryResult } from "./player-postgres-security.js";

export interface HyperdriveBinding { readonly connectionString: string; }
export interface PgClientLike {
  connect():Promise<void>;
  query<Row>(sql:string,parameters?:readonly unknown[]):Promise<{readonly rows:readonly Row[]}>;
  end():Promise<void>;
}
export type PgClientFactory=(connectionString:string)=>PgClientLike;

/**
 * Per-invocation PostgreSQL adapter for Cloudflare Hyperdrive.
 * Hyperdrive owns the cross-request connection pool; this adapter closes each
 * Worker-side client and never keeps a socket in module-global state.
 */
export class HyperdriveSqlExecutor implements SqlTransactionalExecutor {
  private readonly connectionString:string;
  private readonly createClient:PgClientFactory;
  constructor(binding:HyperdriveBinding,createClient:PgClientFactory=(connectionString)=>
    new Client({connectionString}) as unknown as PgClientLike) {
    if(!binding||typeof binding.connectionString!=="string"||!binding.connectionString.trim()) {
      throw new TypeError("Hyperdrive connection string is not configured");
    }
    this.connectionString=binding.connectionString;
    this.createClient=createClient;
  }

  async query<Row>(sql:string,parameters:readonly unknown[]=[]):Promise<SqlQueryResult<Row>> {
    const client=this.createClient(this.connectionString);
    await client.connect();
    try {
      const result=await client.query<Row>(sql,parameters);
      return {rows:result.rows};
    } finally {
      await client.end();
    }
  }

  async transaction<T>(operation:(transaction:SqlExecutor)=>Promise<T>):Promise<T> {
    const client=this.createClient(this.connectionString);
    await client.connect();
    let begun=false;
    try {
      await client.query("BEGIN");
      begun=true;
      const transaction:SqlExecutor={
        query:async <Row>(sql:string,parameters:readonly unknown[]=[]):Promise<SqlQueryResult<Row>>=>{
          const result=await client.query<Row>(sql,parameters);
          return {rows:result.rows};
        }
      };
      const result=await operation(transaction);
      await client.query("COMMIT");
      begun=false;
      return result;
    } catch(error) {
      if(begun) {
        try { await client.query("ROLLBACK"); } catch { /* preserve the original failure */ }
      }
      throw error;
    } finally {
      await client.end();
    }
  }
}
