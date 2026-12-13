import { McpServer } from "@modelcontextprotocol/server";
import { createMcpHandler } from "agents/mcp/server";
import { z } from "zod";

interface Env {
  MCP_BRIDGE_TOKEN: string;
  SALTWATER_PLAYER_ACCESS_KEY: string;
}

interface BootstrapResponse {
  ok?: boolean;
  active?: boolean;
  credential?: string;
}

interface CommandResponse {
  ok?: boolean;
  message?: string;
}

const API_BASE = "https://saltwater-player-api.onrender.com";
const MAX_COMMAND_LENGTH = 256;

function constantTimeEqual(left: string, right: string): boolean {
  let difference = left.length ^ right.length;
  const length = Math.max(left.length, right.length);
  for (let index = 0; index < length; index += 1) {
    difference |= (left.charCodeAt(index) || 0) ^ (right.charCodeAt(index) || 0);
  }
  return difference === 0;
}

function unauthorized(): Response {
  return new Response("Unauthorized", {
    status: 401,
    headers: {
      "Cache-Control": "no-store",
      "WWW-Authenticate": "Bearer"
    }
  });
}

async function executeSaltwaterCommand(
  env: Env,
  commandText: string
): Promise<string> {
  if (
    typeof commandText !== "string" ||
    commandText.trim().length === 0 ||
    commandText.length > MAX_COMMAND_LENGTH
  ) {
    return "Command rejected: enter one valid Saltwater command (maximum 256 characters).";
  }

  if (!env.SALTWATER_PLAYER_ACCESS_KEY) {
    return "Saltwater command service is not configured.";
  }

  let stage = "bootstrap_fetch";
  try {
    const bootstrapResponse = await fetch(`${API_BASE}/api/player/bootstrap`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ access_key: env.SALTWATER_PLAYER_ACCESS_KEY }),
      redirect: "error"
    });

    if (!bootstrapResponse.ok) {
      return "Saltwater sign-in is temporarily unavailable. Try again shortly.";
    }

    stage = "bootstrap_json";
    const bootstrap = await bootstrapResponse.json() as BootstrapResponse;
    if (
      bootstrap.ok !== true ||
      typeof bootstrap.credential !== "string" ||
      bootstrap.credential.length === 0 ||
      bootstrap.credential.length > 512
    ) {
      return "Saltwater could not issue a player session.";
    }

    stage = "command_fetch";
    const commandResponse = await fetch(`${API_BASE}/api/player/command`, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${bootstrap.credential}`,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({ command_text: commandText }),
      redirect: "error"
    });

    if (!commandResponse.ok) {
      return "Saltwater command service is temporarily unavailable.";
    }

    stage = "command_json";
    const result = await commandResponse.json() as CommandResponse;
    const message = typeof result.message === "string"
      ? result.message.slice(0, 2000)
      : "No command response was returned.";

    return result.ok === true
      ? `Saltwater: ${message}`
      : `Command rejected: ${message}`;
  } catch {
    // Return only a fixed stage code; never expose exception text or credentials.
    return `Saltwater connection failed at ${stage}. Retry once; if it repeats, inspect the Worker invocation log.`;
  }
}

function createSaltwaterMcpServer(env: Env): McpServer {
  const server = new McpServer({
    name: "Saltwater Player Bridge",
    version: "1.0.0"
  });

  server.registerTool(
    "saltwater_command",
    {
      description:
        "Execute one command in the existing Saltwater single-player police simulation. " +
        "Uses the configured player identity and the existing Saltwater API authorization and audit controls. " +
        "Use the command syntax supported by Saltwater. Maximum 256 characters.",
      inputSchema: {
        command_text: z.string().min(1).max(MAX_COMMAND_LENGTH)
      }
    },
    async ({ command_text }) => ({
      content: [{
        type: "text",
        text: await executeSaltwaterCommand(env, command_text)
      }]
    })
  );

  return server;
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === "/healthz" && request.method === "GET") {
      return Response.json(
        { ok: true, service: "saltwater-mcp-bridge" },
        { headers: { "Cache-Control": "no-store" } }
      );
    }

    if (url.pathname !== "/mcp") {
      return new Response("Not found", { status: 404 });
    }

    const expectedToken = env.MCP_BRIDGE_TOKEN || "";
    const authorization = request.headers.get("Authorization") || "";
    const suppliedToken = authorization.startsWith("Bearer ")
      ? authorization.slice(7).trim()
      : "";

    if (
      expectedToken.length < 32 ||
      !suppliedToken ||
      !constantTimeEqual(suppliedToken, expectedToken)
    ) {
      return unauthorized();
    }

    // A fresh stateless handler per request keeps request-specific secrets out
    // of shared global state and requires no Durable Object or database.
    const handler = createMcpHandler(
      () => createSaltwaterMcpServer(env),
      {
        route: "/mcp",
        allowedOriginHostnames: ["chatgpt.com", "chat.openai.com"]
      }
    );

    return handler(request, env, ctx);
  }
};
