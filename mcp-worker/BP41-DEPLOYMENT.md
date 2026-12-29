# BP41 MCP Worker deployment

This deployment marker ensures the existing Saltwater MCP Worker receives the merged BP41 recovery-dispatch guard. The deployment workflow runs the Worker typecheck and parser tests, then deploys the existing Worker using its existing Cloudflare credentials.

No Neon resource provisioning or database writes are part of this deployment.
