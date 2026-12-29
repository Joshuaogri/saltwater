# BP41 MCP Worker deployment

This deployment marker ensures the existing Saltwater MCP Worker receives the merged BP41 recovery-dispatch guard. The deployment workflow runs the Worker typecheck and parser tests, then deploys the existing Worker using its existing Cloudflare credentials.

No Neon resource provisioning or database writes are part of this deployment.

## Neon migration dispatcher version 29

The Cloudflare MCP dispatch guard now permits only `through_version: "29"` for the approved `neon-production-migration-apply.yml` workflow. It retains the exact-plan SHA-256, database-byte baseline, maximum-growth, and `APPROVED:<plan SHA>` checks for apply mode. This deployment only updates the MCP Worker; it does not run a Neon preflight, apply a migration, provision database resources, or import residents.
