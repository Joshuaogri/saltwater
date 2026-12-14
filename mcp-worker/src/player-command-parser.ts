import { PLAYER_COMMAND_BY_TOKEN } from "./player-commands.js";

/**
 * Parsing primitives for the TypeScript Saltwater command boundary.
 *
 * This module deliberately does not dispatch commands or authorize actions.
 * The full command-specific validator is being ported in separately tested
 * stages; production routing remains on the Python runtime until parity.
 */

export type TokenizeError = "malformed_syntax";

export type TokenizeResult =
  | { readonly ok: true; readonly tokens: readonly string[] }
  | { readonly ok: false; readonly error: TokenizeError };

/**
 * POSIX-style shell tokenization for the command forms used by Saltwater.
 * Supports whitespace separation, single/double quotes and backslash escapes.
 * Empty quoted strings remain explicit arguments, matching shlex.split.
 */
export function tokenizePlayerCommand(input: string): TokenizeResult {
  const tokens: string[] = [];
  let token = "";
  let tokenStarted = false;
  let quote: "'" | '"' | null = null;
  let escaped = false;

  for (let index = 0; index < input.length; index += 1) {
    const char = input[index];

    if (escaped) {
      token += char;
      tokenStarted = true;
      escaped = false;
      continue;
    }

    if (quote === "'") {
      if (char === "'") quote = null;
      else token += char;
      tokenStarted = true;
      continue;
    }

    if (quote === '"') {
      if (char === '"') {
        quote = null;
      } else if (char === "\\") {
        const next = input[index + 1];
        if (next === '"' || next === "\\") {
          escaped = true;
        } else {
          token += char;
        }
      } else {
        token += char;
      }
      tokenStarted = true;
      continue;
    }

    if (char === "'" || char === '"') {
      quote = char;
      tokenStarted = true;
    } else if (char === "\\") {
      escaped = true;
      tokenStarted = true;
    } else if (/\s/.test(char)) {
      if (tokenStarted) {
        tokens.push(token);
        token = "";
        tokenStarted = false;
      }
    } else {
      token += char;
      tokenStarted = true;
    }
  }

  if (escaped || quote !== null) {
    return { ok: false, error: "malformed_syntax" };
  }
  if (tokenStarted) tokens.push(token);
  return { ok: true, tokens: Object.freeze(tokens) };
}

/** Hidden truth is revealed only by the exact standalone canonical trigger. */
export function isExactHiddenTruthRevealTrigger(input: unknown): boolean {
  return typeof input === "string" && input === "bingo";
}

export type PlayerCommandParseErrorCode =
  | "empty_input"
  | "malformed_syntax"
  | "unknown_command"
  | "missing_argument"
  | "invalid_argument_count"
  | "invalid_value";

export interface LexedPlayerCommand {
  readonly originalText: string;
  readonly suppliedToken: string;
  readonly normalizedToken: string;
  readonly arguments: readonly string[];
}

/**
 * Lexes one command and applies only the shared top-level command-name rules.
 * It is intentionally not a substitute for the full Python validator yet.
 */
export function lexPlayerCommand(input: string): 
  | { readonly ok: true; readonly value: LexedPlayerCommand }
  | { readonly ok: false; readonly error: PlayerCommandParseErrorCode } {
  if (typeof input !== "string" || input.trim().length === 0) {
    return { ok: false, error: "empty_input" };
  }
  const tokenized = tokenizePlayerCommand(input);
  if (!tokenized.ok) return { ok: false, error: "malformed_syntax" };
  if (tokenized.tokens.length === 0) return { ok: false, error: "empty_input" };

  const [suppliedToken, ...args] = tokenized.tokens;
  return {
    ok: true,
    value: Object.freeze({
      originalText: input,
      suppliedToken,
      normalizedToken: suppliedToken.toLocaleLowerCase("en-US"),
      arguments: Object.freeze(args)
    })
  };
}

/** Match Python's optional canonical spacing/token gate without rewriting input. */
export function hasCanonicalPlayerCommandForm(input: string, tokens: readonly string[]): boolean {
  return input === input.trim() &&
    input === tokens.join(" ") &&
    tokens.length > 0 &&
    input.split(/\\s+/)[0] === tokens[0];
}


export interface PlayerCommandValidationError {
  readonly code: PlayerCommandParseErrorCode;
  readonly message: string;
  readonly suppliedToken: string;
}

export type PlayerCommandValidationResult =
  | { readonly ok: true; readonly token: string; readonly arguments: readonly string[] }
  | { readonly ok: false; readonly error: PlayerCommandValidationError };

const WORKSPACE_IDS = new Set([
  "home", "operations", "cases", "people", "evidence-scenes",
  "department", "legal-custody", "resources-finance",
  "reports-notifications", "system-status"
]);
const INSPECT_ENTITY_TYPES = new Set([
  "property", "address", "building", "premises", "unit",
  "access_point", "business", "establishment"
]);
const UUID_PATTERN = /^(?:[0-9a-fA-F]{32}|[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}|\\{[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\\}|urn:uuid:[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})$/;

function validationFailure(
  code: PlayerCommandParseErrorCode,
  message: string,
  suppliedToken: string
): PlayerCommandValidationResult {
  return { ok: false, error: Object.freeze({ code, message, suppliedToken }) };
}

/**
 * Validates the first four BP04/BP02 command families whose rules have been
 * directly compared with runtime/player_commands.py. Other command families
 * intentionally return unsupported here; they are not considered validated.
 */
export function validatePlayerCommandArguments(
  token: string,
  args: readonly string[],
  suppliedToken = token
): PlayerCommandValidationResult {
  const known = PLAYER_COMMAND_BY_TOKEN[token];
  if (!known) {
    return validationFailure("unknown_command", `Unknown command: ${suppliedToken}. Type help.`, suppliedToken);
  }

  if (token === "workspace") {
    if (args.length === 0) return validationFailure("missing_argument", "Use workspace <exact-id>. Type workspaces.", suppliedToken);
    if (args.length !== 1) return validationFailure("invalid_argument_count", "workspace accepts exactly one workspace ID.", suppliedToken);
    if (!WORKSPACE_IDS.has(args[0])) return validationFailure("invalid_value", `Unknown workspace ID: ${args[0]}`, suppliedToken);
  } else if (token === "find") {
    if (args.length === 0) return validationFailure("missing_argument", "Use find address|property|business <search text>.", suppliedToken);
    if (!new Set(["address", "property", "business"]).has(args[0])) {
      return validationFailure("invalid_value", "find supports address, property or business.", suppliedToken);
    }
    if (args.length < 2) return validationFailure("missing_argument", "Use find <type> <search text>.", suppliedToken);
    if (args.slice(1).join(" ").trim().length < 2) {
      return validationFailure("invalid_value", "Search text must contain at least two characters.", suppliedToken);
    }
  } else if (token === "inspect") {
    if (args.length !== 2) {
      return validationFailure("invalid_argument_count", "Use inspect <entity-type> <stable-id>.", suppliedToken);
    }
    if (!INSPECT_ENTITY_TYPES.has(args[0])) {
      return validationFailure("invalid_value", "Unsupported BP04 entity type.", suppliedToken);
    }
  } else if (token === "navigate") {
    if (args.length === 2 && args[0] === "road") {
      if (!args[1].trim() || args[1].length > 120) {
        return validationFailure("invalid_value", "Enter an atlas road name (maximum 120 characters).", suppliedToken);
      }
    } else if (args.length === 3) {
      if (args[0] !== "car" && args[0] !== "walk") {
        return validationFailure("invalid_value", "Route preview supports car or walk.", suppliedToken);
      }
      if (args.slice(1).some(value => !value.trim() || value.length > 160)) {
        return validationFailure("invalid_value", "Enter exact canonical BP02 endpoint IDs (maximum 160 characters).", suppliedToken);
      }
    } else {
      return validationFailure(
        "invalid_argument_count",
        'Use navigate road "exact atlas road name" or navigate car|walk <origin-id> <destination-id>.',
        suppliedToken
      );
    }
  } else if (token === "travel") {
    const action = args[0] ?? "";
    if (action === "status" && args.length === 1) {
      // Valid status query.
    } else if (action === "start" && args.length === 5) {
      if (args[1] !== "car" && args[1] !== "walk") {
        return validationFailure("invalid_value", "Travel supports car or walk.", suppliedToken);
      }
      if (args.slice(2, 4).some(value => !value.trim() || value.length > 160)) {
        return validationFailure("invalid_value", "Enter exact BP02 origin and destination IDs.", suppliedToken);
      }
      if (!UUID_PATTERN.test(args[4])) {
        return validationFailure("invalid_value", "Journey reference must be a UUID.", suppliedToken);
      }
    } else if ((action === "continue" || action === "stop") && args.length === 2) {
      if (!UUID_PATTERN.test(args[1])) {
        return validationFailure("invalid_value", "Journey reference must be a UUID.", suppliedToken);
      }
    } else {
      return validationFailure(
        "invalid_argument_count",
        "Use travel start car|walk <origin-id> <destination-id> <journey-uuid>, travel continue|stop <journey-uuid>, or travel status.",
        suppliedToken
      );
    }
  } else {
    return validationFailure("invalid_value", `The ${token} command validator has not yet been ported.`, suppliedToken);
  }

  return {
    ok: true,
    token,
    arguments: Object.freeze([...args])
  };
}
