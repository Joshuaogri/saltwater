const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const app = fs.readFileSync(path.join(__dirname, "..", "app.js"), "utf8");

test("player-facing browser code does not persist protected output or expose unguarded export surfaces", () => {
  for (const pattern of [
    /sessionStorage/,
    /navigator\.clipboard/,
    /window\.print\s*\(/,
    /URL\.createObjectURL/,
    /new\s+Blob\s*\(/,
    /navigator\.share/,
  ]) {
    assert.doesNotMatch(app, pattern);
  }
  assert.match(app, /PLAYER_RESUME_STORAGE_KEY="saltwater\.player\.resume\.v1"/);
  assert.match(app, /localStorage\.setItem\(PLAYER_RESUME_STORAGE_KEY/);
  assert.doesNotMatch(app, /localStorage\.setItem\([^,]+,\s*playerCredential/);
  assert.doesNotMatch(app, /download\s*=/i);
});

test("runtime command output is rendered as text rather than executable markup", () => {
  assert.match(app, /function renderPagedText\(output,status,text\)/);
  assert.match(app, /output\.textContent=lines\.slice/);
  assert.match(app, /data\.message\|\|"Command unavailable\."/);
  assert.match(app, /renderPagedText\(output,\s*status,\s*data\.message/);
});

test("BP41 message fields are escaped before insertion into the inbox markup", () => {
  assert.match(app, /esc\(item\.subject\)/);
  assert.match(app, /esc\(item\.peer\)/);
  assert.match(app, /esc\(body\)/);
  assert.match(app, /esc\(subject\)/);
});

test("player sign-out revokes the in-memory bearer session through the authenticated API", () => {
  assert.match(app, /player-signout-button/);
  assert.match(app, /PLAYER_API\+"\/api\/player\/logout"/);
  assert.match(app, /"Authorization":"Bearer "\+playerCredential/);
  assert.match(app, /minlength="13"/);
});

test("browser history stores workspace routes only, not command or record payloads", () => {
  assert.match(app, /history\.pushState\(null,\s*["']["'],\s*["']#["']\s*\+\s*page\)/);
  assert.doesNotMatch(app, /history\.pushState\([^\n]*(?:data\.message|record\.payload|playerCredential)/);
});
