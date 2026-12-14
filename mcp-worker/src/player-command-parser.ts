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
