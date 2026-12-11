/**
 * Retired unauthenticated geography search endpoint.
 *
 * Search is available through the authenticated Saltwater player command
 * boundary. Do not restore direct database search here without a BP42-backed
 * identity, record/source authorization, redaction and no-store response gate.
 */
module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "private, no-store, max-age=0");
  res.setHeader("Vary", "Cookie, Authorization");
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.setHeader("Referrer-Policy", "no-referrer");
  if (req.method !== "GET") {
    res.setHeader("Allow", "GET");
    return res.status(405).json({ error: "Method not allowed" });
  }
  return res.status(503).json({
    error: "Direct search is disabled until BP42 authorization is connected. Use the authenticated player interface."
  });
};
