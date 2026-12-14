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
