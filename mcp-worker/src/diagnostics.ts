export interface SafeErrorDetails {
  errorName: string;
  errorMessage: string;
}

/**
 * Extract a bounded upstream error description without logging credentials.
 * Fetch implementations often attach the useful network failure to Error.cause.
 */
export function safeErrorDetails(error: unknown, secret = ""): SafeErrorDetails {
  const primary = error instanceof Error ? error : new Error(String(error));
  const cause = primary.cause instanceof Error ? primary.cause : null;
  let message = primary.message;
  if (cause && cause.message && cause.message !== message) {
    message = `${message}; cause: ${cause.message}`;
  }

  if (secret) message = message.split(secret).join("[redacted]");
  message = message.replace(/Bearer\s+[^\s,;]+/gi, "Bearer [redacted]");
  message = message.replace(/[\r\n\t]+/g, " ").slice(0, 400);

  return {
    errorName: primary.name.slice(0, 80),
    errorMessage: message || "No error message was provided."
  };
}
