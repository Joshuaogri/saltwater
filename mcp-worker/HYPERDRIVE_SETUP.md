# Saltwater Worker database binding — operator setup

This repository contains a PostgreSQL executor for Cloudflare Hyperdrive. The executor is not wired into the live MCP request path yet. The Python player API remains active until domain parity and cutover checks are complete.

## Plan and compatibility

- Cloudflare documents Hyperdrive as available on Workers Free and Paid plans.
- This project uses the `pg` driver; Cloudflare's documented minimum supported version for Hyperdrive is 8.16.3.
- Keep the existing `nodejs_compat` compatibility flag enabled.
- Create a Hyperdrive binding for the existing Neon database; do not create a replacement database.

## Create the connection

1. In Neon, create a dedicated database role for the Worker. Grant only the privileges required by the runtime schemas and functions. Use a non-pooled connection string when creating the Hyperdrive configuration.
2. In Cloudflare, open Workers & Pages → Hyperdrive and create a configuration for the existing Neon endpoint. Alternatively, use:

```sh
npx wrangler hyperdrive create saltwater-neon --connection-string='<NEON_NON_POOLED_CONNECTION_STRING>'
```

3. Keep the connection string out of source control, chat messages, GitHub files and ordinary logs. Cloudflare stores the origin credentials in the Hyperdrive configuration.
4. Add the returned Hyperdrive configuration ID to `mcp-worker/wrangler.jsonc`:

```jsonc
"hyperdrive": [
  { "binding": "HYPERDRIVE", "id": "<HYPERDRIVE_CONFIG_ID>" }
]
```

## Safety boundary

- Creating the binding is an infrastructure change and requires explicit operator approval.
- Do not switch the MCP Worker from the Python API to the TypeScript runtime until the complete command catalogue, domain services, authorization, persistence, NPC Director behaviour and regression suite have passed.
- Do not run migrations, seed data, or write production Neon records as part of this setup.
- The current executor opens and closes a Worker-side PostgreSQL client per request; Hyperdrive manages the underlying connection pool.
