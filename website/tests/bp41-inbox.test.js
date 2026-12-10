const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");

const app = fs.readFileSync(path.join(__dirname, "..", "app.js"), "utf8");
const css = fs.readFileSync(path.join(__dirname, "..", "styles.css"), "utf8");

test("BP41 has a dedicated Messages and Correspondence player screen", () => {
  assert.match(app, /function bp41InboxPage\(\)/);
  assert.match(app, /p==="reports-notifications"\)\{title="Messages & reports";out=bp41InboxPage\(\)\}/);
  assert.match(app, /id==="reports-notifications"/);
});

test("BP41 mailbox separates Inbox, Sent, Drafts, Notifications, Reports and Archive", () => {
  for (const folder of ["inbox", "sent", "drafts", "notifications", "reports", "archive", "compose"]) {
    assert.ok(app.includes('["' + folder + '"'), "missing mailbox view " + folder);
    assert.ok(app.includes('data-bp41-view="' + folder + '"') || app.includes('data-bp41-view="'+folder+'"'), "missing navigation target " + folder);
  }
});

test("BP41 screen includes mailbox folders, metrics, search, message preview and composition", () => {
  const start = app.indexOf("function bp41InboxPage(){");
  const end = app.indexOf("function playerWorkspacePage(key){", start);
  assert.ok(start >= 0 && end > start);
  const ctx = { S: { bp41View: "inbox" }, pageHead: (...args) => args.join(" | ") };
  vm.createContext(ctx);
  vm.runInContext(app.slice(start, end), ctx);
  const html = ctx.bp41InboxPage();
  for (const label of ["MAILBOX", "INBOX", "SENT ITEMS", "AUTOMATED ALERTS", "OFFICIAL REPORTS",
    "Compose message", "MESSAGE PREVIEW", "Nothing here yet", "Live records are not being simulated"]) {
    assert.ok(html.includes(label), "missing rendered BP41 element: " + label);
  }
  assert.match(html, /data-bp41-view="compose"/);
  assert.match(html, /<textarea/);
  assert.match(html, /<select/);
});

test("BP41 never invents message or notification activity while its service is disconnected", () => {
  const start = app.indexOf("function bp41InboxPage(){");
  const end = app.indexOf("function playerWorkspacePage(key){", start);
  const ctx = { S: { bp41View: "inbox" }, pageHead: (...args) => args.join(" | ") };
  vm.createContext(ctx);
  vm.runInContext(app.slice(start, end), ctx);
  const html = ctx.bp41InboxPage();
  assert.match(html, /SERVICE CONNECTION PENDING/);
  assert.match(html, /No sample messages or fabricated activity are shown/);
  assert.match(html, /<button type="button" disabled>Send message/);
});

test("BP41 mailbox is responsive and has a distinct three-pane desktop layout", () => {
  assert.match(css, /\.bp41-mail-layout\{display:grid;grid-template-columns:190px minmax\(280px,\.92fr\) minmax\(320px,1\.18fr\)/);
  assert.match(css, /@media\(max-width:650px\)\{\.bp41-commandbar/);
  for (const selector of [".bp41-mail-sidebar", ".bp41-message-list", ".bp41-reading-pane", ".bp41-overview", ".bp41-integrity-note"]) {
    assert.ok(css.includes(selector), "missing style " + selector);
  }
});
