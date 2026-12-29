const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const app = fs.readFileSync(path.join(__dirname, "..", "app.js"), "utf8");
const css = fs.readFileSync(path.join(__dirname, "..", "styles.css"), "utf8");

test("BP41 has a dedicated Messages and Correspondence player screen", () => {
  assert.match(app, /function bp41InboxPage\(\)/);
  assert.ok(app.includes('else if(p==="reports-notifications"){title=PLAYER_WORKSPACE_PANELS["reports-notifications"].title+" · Messages";out=bp41InboxPage()}'));
  assert.ok(app.includes('id==="reports-notifications"'));
});

test("BP41 mailbox separates Inbox, Sent, Drafts, Notifications, Reports and Archive", () => {
  for (const folder of ["inbox", "sent", "drafts", "notifications", "reports", "archive"]) {
    assert.ok(app.includes('["' + folder + '"'), "missing mailbox view " + folder);
  }
  assert.match(app, /data-bp41-view="\$\{id\}"/);
  assert.match(app, /data-bp41-view="compose"/);
});

test("BP41 screen includes mailbox folders, metrics, search, message preview and composition", () => {
  const start = app.indexOf("function bp41InboxPage(){");
  const end = app.indexOf("function render(){", start);
  assert.ok(start >= 0 && end > start);
  const screen = app.slice(start, end);
  for (const label of ["MAILBOX", "INBOX", "SENT ITEMS", "AUTOMATED ALERTS", "OFFICIAL REPORTS",
    "Compose message", "MESSAGE PREVIEW", "Nothing here yet", "bp41-overview", "bp41-search"]) {
    assert.ok(screen.includes(label), "missing BP41 element: " + label);
  }
  assert.match(screen, /<textarea/);
  assert.match(screen, /<select/);
});

test("BP41 shows only live records returned by the authenticated player runtime", () => {
  const start = app.indexOf("function bp41InboxPage(){");
  const end = app.indexOf("function render(){", start);
  const screen = app.slice(start, end);
  assert.match(screen, /Live records only/);
  assert.match(screen, /signed-in player runtime/);
  assert.match(screen, /No sample messages or fabricated activity are shown/);
  assert.match(app, /async function bp41Command\(command\)/);
  assert.match(app, /mail directory/);
});

test("BP41 mailbox is responsive and has a distinct three-pane desktop layout", () => {
  assert.match(css, /\.bp41-mail-layout\{display:grid;grid-template-columns:190px minmax\(280px,\.92fr\) minmax\(320px,1\.18fr\)/);
  assert.match(css, /@media\(max-width:650px\)\{\.bp41-commandbar/);
  for (const selector of [".bp41-mail-sidebar", ".bp41-message-list", ".bp41-reading-pane", ".bp41-overview", ".bp41-integrity-note"]) {
    assert.ok(css.includes(selector), "missing style " + selector);
  }
});

test("BP41 Reports folder loads the durable report list and opens a report snapshot", () => {
  assert.match(app, /"reports"\]\.includes\(view\)\)return/);
  assert.match(app, /S\.bp41View==="reports"\?"mail report ":"mail open "/);
  assert.match(app, /mail report /);
  assert.match(app, /Issued reports available to your role will appear here/);
});

test("BP41 report reading pane exposes provenance and integrity metadata", () => {
  for (const label of ["REPORT DETAILS", "Source versions", "Output SHA-256", "Reconciliation", "Limitations"]) {
    assert.ok(app.includes(label), "missing report provenance field " + label);
  }
});


test("BP41 drafts are loaded from the runtime and can be saved and sent", () => {
  assert.match(app, /\["inbox","sent","drafts","archive","notifications","reports"\]\.includes\(view\)/);
  assert.match(app, /mail draft /);
  assert.match(app, /mail send-draft /);
  assert.match(app, /id="bp41-save-draft"/);
  assert.match(app, /id="bp41-send-draft"/);
});
