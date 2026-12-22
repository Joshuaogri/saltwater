const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const source = fs.readFileSync(require("node:path").join(__dirname, "..", "academy-data.js"), "utf8");
const sandbox = { window: {} };
vm.runInNewContext(source, sandbox);
const schools = sandbox.window.SALTWATER_ACADEMY.schools;

test("BP32 exposes fourteen distinct Academy schools and offices", () => {
  assert.equal(schools.length, 14);
  assert.equal(new Set(schools.map(x => x.id)).size, 14);
  assert.ok(schools.every(x => x.name && x.remit && x.pathways.length && x.courses.length));
});

test("Recruit School has eight mandatory foundation modules", () => {
  const recruit = schools.find(x => x.id === "recruit");
  assert.equal(recruit.courses.length, 8);
  assert.match(recruit.courses[7][0], /Integrated practical scenario and final examination/);
});

test("Intelligence College has five progression levels", () => {
  const intelligence = schools.find(x => x.id === "intelligence");
  assert.deepEqual(Array.from(intelligence.pathways), [
    "Level I — Intelligence Foundations",
    "Level II — Intelligence Practitioner",
    "Level III — Senior Analyst",
    "Level IV — Specialist Pathways",
    "Level V — Intelligence Leadership"
  ]);
});

test("Aviation and Honours have distinct qualifications and individual assessment records", () => {
  const aviation = schools.find(x => x.id === "aviation");
  const honours = schools.find(x => x.id === "honours");
  assert.ok(aviation.awards.includes("Qualified Pilot"));
  assert.ok(aviation.records.some(x => /[Vv]alidity\/renewal/.test(x)));
  assert.ok(honours.records.some(x => /Individual referral/.test(x)));
  assert.ok(honours.remit.includes("officer's actual contribution"));
});

test("every school has clickable-content source material for all major sections", () => {
  for (const school of schools) {
    assert.ok(school.pathways.length >= 3, school.id);
    assert.ok(school.courses.length >= 3, school.id);
    assert.ok(school.assessments.length >= 2, school.id);
    assert.ok(school.awards.length >= 1, school.id);
    assert.ok(school.records.length >= 3, school.id);
  }
});

const workspaceSource = fs.readFileSync(require("node:path").join(__dirname, "..", "blueprint-workspaces.js"), "utf8");
vm.runInNewContext(workspaceSource, sandbox);
const workspaces = sandbox.window.SALTWATER_BLUEPRINT_WORKSPACES;

test("all 44 blueprints have dedicated gameplay workspace definitions", () => {
  assert.equal(Object.keys(workspaces).length, 44);
  for (let n = 1; n <= 44; n++) {
    const id = "BP" + String(n).padStart(2, "0");
    const p = workspaces[id];
    assert.ok(p, id);
    for (const key of ["goal", "player", "npc", "records", "flow", "links"]) {
      assert.ok(typeof p[key] === "string" ? p[key].length > 20 : Array.isArray(p[key]) && p[key].length > 0, id + " " + key);
    }
    assert.ok(p.links.every(x => /^BP\d{2}$/.test(x)), id + " links");
  }
});

test("section workspaces expose five meaningful detail levels", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  for (const route of ["overview", "workflow", "records", "roles", "connections"]) {
    assert.ok(app.includes('["' + route + '"'), route);
    assert.ok(app.includes('kind === "' + route + '"') || app.includes('kind==="' + route + '"'), route);
  }
});

test("BP32 workspace explains career-long Academy and specialist progression", () => {
  const p = workspaces.BP32;
  assert.match(p.goal, /Academy/);
  assert.match(p.player, /CPD|courses/);
  assert.match(p.npc, /instructors/);
  assert.match(p.records, /qualifications/);
  assert.ok(p.links.includes("BP06") && p.links.includes("BP07"));
});

test("rendered blueprint and section pages contain working nested navigation targets", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const bpStart = app.indexOf("const BP=") + 9;
  const bpEnd = app.indexOf(";" + String.fromCharCode(10) + "const GROUPS=", bpStart);
  assert.ok(bpStart >= 9 && bpEnd > bpStart, "blueprint catalogue is present");
  const bp = vm.runInNewContext("(" + app.slice(bpStart, bpEnd) + ")");
  const byId = Object.fromEntries(bp.map(x => [x[0], x]));
  const helpers = {
    BP: bp, byId, window: sandbox.window,
    esc: x => String(x),
    statusName: x => String(x),
    pageHead: (...x) => x.join(" "),
    note: (...x) => x.join(" "),
    panel: (...x) => x.join(" "),
    list: x => JSON.stringify(x),
    tag: x => String(x),
    home: () => "HOME"
  };
  const start = app.indexOf("function divisionPage(b){");
  const end = app.indexOf("function recordsPage(){", start);
  assert.ok(start >= 0 && end > start, "workspace render functions are present");
  vm.createContext(helpers);
  vm.runInContext(app.slice(start, end), helpers);
  for (const b of bp) {
    const divisionHtml = helpers.divisionPage(b);
    for (const [i, section] of b[6].split("|").entries()) {
      const target = b[0] === "BP32" && /academy/i.test(section) ? "academy" : "section~" + b[0] + "~" + i;
      assert.ok(divisionHtml.includes('data-go="' + target + '"'), b[0] + " section " + section);
      if (target === "academy") continue;
      const sectionHtml = helpers.sectionPage("section~" + b[0] + "~" + i);
      for (const view of ["overview", "workflow", "records", "roles", "connections"]) {
        assert.ok(sectionHtml.includes('section-detail~' + b[0] + '~' + i + '~' + view), b[0] + " " + section + " " + view);
        const detail = helpers.sectionDetailPage("section-detail~" + b[0] + "~" + i + "~" + view);
        assert.ok(detail.length > 100, b[0] + " " + section + " detail " + view);
      }
    }
  }
});

test("blueprint pages link only to existing, functional player screens", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const start = app.indexOf("function relatedWorkspaceLinks(id){");
  const end = app.indexOf("function recordsPage(){", start);
  assert.ok(start >= 0 && end > start, "related screen mapping is present");
  const ctx = { esc: x => String(x) };
  vm.createContext(ctx);
  vm.runInContext(app.slice(start, end), ctx);
  const expected = {
    BP02: ["map"],
    BP04: ["property", "businesses", "organisations"],
    BP32: ["training"],
    BP38: ["records"],
    BP40: ["console"],
    BP43: ["tests"]
  };
  for (const [bp, routes] of Object.entries(expected)) {
    assert.deepEqual(Array.from(ctx.relatedFor(bp), x => x[0]), routes, bp);
    const html = ctx.relatedWorkspaceLinks(bp);
    for (const route of routes) assert.ok(html.includes('data-go="' + route + '"'), bp + " " + route);
  }
  const valid = new Set(["home","map","records","property","businesses","organisations","training","academy","console","tests"]);
  for (const bp of Object.keys(expected)) for (const link of ctx.relatedFor(bp)) assert.ok(valid.has(link[0]), bp + " invalid route " + link[0]);
});

test("blueprint overview and nested detail pages expose contextual playable-screen shortcuts", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  assert.ok(app.includes('panel("Open existing game screens"'));
  assert.ok(app.includes('panel("Existing game screens"'));
  assert.ok(app.includes("relatedWorkspaceLinks(b[0])"));
  assert.ok(app.includes("relatedWorkspaceLinks(bpId)"));
});

test("keyboard users can skip navigation and identify the active workspace", () => {
  const html = fs.readFileSync(require("node:path").join(__dirname, "..", "index.html"), "utf8");
  const css = fs.readFileSync(require("node:path").join(__dirname, "..", "styles.css"), "utf8");
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  assert.match(html, /class="skip-link" href="#view"/);
  assert.match(html, /id="view" class="view" tabindex="-1"/);
  assert.match(html, /CHECKING PLAYER SESSION/);
  assert.doesNotMatch(html, /RUNTIME NOT CONNECTED/);
  assert.match(css, /:focus-visible/);
  assert.match(css, /\.skip-link:focus/);
  assert.match(app, /aria-current="page"/);
  assert.match(app, /\$\("view"\)\.focus\(\{preventScroll:true\}\)/);
});

test("nested routes retain their owning blueprint and Academy sidebar context", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const start = app.indexOf("function activeBlueprintId(){");
  const end = app.indexOf("function nav(){", start);
  assert.ok(start >= 0 && end > start);
  const ctx = { S: { page: "home" }, byId: { BP02:{}, BP04:{}, BP32:{}, BP38:{}, BP40:{}, BP43:{} } };
  vm.createContext(ctx);
  vm.runInContext(app.slice(start, end), ctx);
  for (const [route, bp] of [
    ["BP02","BP02"], ["section~BP04~2","BP04"],
    ["section-detail~BP32~0~workflow","BP32"],
    ["academy-school~INTELLIGENCE","BP32"], ["records","BP38"],
    ["console","BP40"], ["tests","BP43"]
  ]) {
    ctx.S.page = route;
    assert.equal(ctx.activeBlueprintId(), bp, route);
  }
  ctx.S.page = "academy-school~INTELLIGENCE";
  assert.equal(ctx.quickWorkspaceActive("academy"), true);
});

test("player console keeps local navigation and sends game commands to the trusted bridge", async () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const confirmationStart = app.indexOf("function requiresGameplayConfirmation(raw){");
  const start = app.indexOf("async function runConsoleNavigation(event){");
  const end = app.indexOf("function testsPage(){", start);
  assert.ok(confirmationStart >= 0 && start > confirmationStart && end > start);
  const field = { value: "workspace BP32", focus() {} };
  const output = { textContent: "" };
  const calls = [];
  const requests = [];
  const ctx = {
    $: id => id === "player-command-input" ? field : id === "player-command-output" ? output : null,
    S: { page: "console" },
    playerCredential: "test-session-credential",
    PLAYER_API: "https://saltwater-player-api.onrender.com",
    byId: { BP32: {}, BP04: {} },
    activeBlueprintId: () => "BP40",
    go: route => calls.push(route),
    history: { back: () => calls.push("back") },
    window: { confirm: () => true },
    renderPagedText: (target,status,text) => { target.textContent=text; },
    fetch: async (url, options) => {
      requests.push({url, options});
      return {ok:true, json:async()=>({ok:true,message:"Game command accepted."})};
    }
  };
  vm.createContext(ctx);
  vm.runInContext("let playerCredential = null;\n" + app.slice(confirmationStart, start) + app.slice(start, end) + "\nfunction setTestPlayerCredential(value){playerCredential=value;}", ctx);
  ctx.setTestPlayerCredential("test-session-credential");
  await ctx.runConsoleNavigation({ preventDefault() {} });
  assert.deepEqual(calls, ["BP32"]);
  field.value = "workspace operations";
  await ctx.runConsoleNavigation({ preventDefault() {} });
  assert.deepEqual(calls, ["BP32","operations"]);
  assert.equal(requests.length, 0, "workspace navigation remains local");
  field.value = "recruit";
  await ctx.runConsoleNavigation({ preventDefault() {} });
  assert.equal(requests.length, 1);
  assert.equal(requests[0].url, "https://saltwater-player-api.onrender.com/api/player/command");
  assert.equal(requests[0].options.method, "POST");
  assert.equal(requests[0].options.headers.Authorization, "Bearer test-session-credential");
  assert.deepEqual(JSON.parse(requests[0].options.body), {command_text:"recruit"});
  assert.match(output.textContent, /Game command accepted/);
  ctx.window.confirm = () => false;
  field.value = "arrest execute ARREST-001";
  await ctx.runConsoleNavigation({ preventDefault() {} });
  assert.equal(requests.length, 1, "cancelled command must not reach the player API");
  assert.equal(field.value, "arrest execute ARREST-001", "cancelled command draft is preserved");
  assert.match(output.textContent, /Cancelled. No game command was sent/);
  assert.match(app, /id="player-command-form"/);
  assert.match(app, /id="player-command-input"/);
});

test("BP40 record search uses the authenticated BP04 lookup command", async () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const start = app.indexOf("function recordsPage(){");
  const end = app.indexOf("function consolePage(){", start);
  assert.ok(start >= 0 && end > start);
  const fields = {
    "record-q": { value: "Market Street" },
    "record-type": { value: "address" },
    "record-search-status": { textContent: "" },
    "record-search-results": { id:"record-search-results", textContent: "" }
  };
  const requests = [];
  const ctx = {
    $: id => fields[id] || null,
    PLAYER_API: "https://saltwater-player-api.onrender.com",
    document: {getElementById:()=>({innerHTML:"",querySelector:()=>null})},
    fetch: async (url, options) => {
      requests.push({url, options});
      return {ok:true, json:async()=>({ok:true,message:"Matches: 1\\nADDR-001 | Market Street | property SWPROP-001\\n  source: BP04:ADDR-SOURCE-1\\nUse inspect <entity-type> <stable-id> for full details, source and uncertainty where recorded."})};
    }
  };
  vm.createContext(ctx);
  vm.runInContext("let playerCredential = null;\n" + app.slice(start, end) +
    "\nfunction setTestPlayerCredential(value){playerCredential=value;}", ctx);
  ctx.setTestPlayerCredential("test-session-credential");
  await ctx.runRecordSearch({preventDefault(){}});
  assert.equal(requests.length, 1);
  assert.equal(requests[0].url, "https://saltwater-player-api.onrender.com/api/player/command");
  assert.equal(requests[0].options.headers.Authorization, "Bearer test-session-credential");
  assert.deepEqual(JSON.parse(requests[0].options.body), {command_text:"find address Market Street"});
  assert.match(fields["record-search-results"].textContent, /ADDR-001/);
  assert.match(fields["record-search-results"].textContent, /BP04:ADDR-SOURCE-1/);
  assert.match(fields["record-search-status"].textContent, /Search complete/);
  assert.match(fields["record-search-status"].textContent, /Retrieved .* UTC/);
});

test("BP40 console reports the trusted backend bridge and Render player-session boundary", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const runtime = fs.readFileSync(require("node:path").join(__dirname, "..", "..", "runtime", "player_command_runtime.py"), "utf8");
  const adapter = fs.readFileSync(require("node:path").join(__dirname, "..", "..", "runtime", "player_host_adapter.py"), "utf8");
  const contract = fs.readFileSync(require("node:path").join(__dirname, "..", "..", "docs", "integration", "CHATGPT-PLAYER-RUNTIME-CONTRACT.md"), "utf8");
  assert.match(runtime, /class PostgresPlayerCommandRuntime/);
  assert.match(runtime, /bind_authorized_player_commands/);
  assert.match(adapter, /class TrustedPlayerHostAdapter/);
  assert.match(adapter, /PostgresPlayerCommandRuntime/);
  assert.match(contract, /POST \/api\/player\/command/);
  assert.match(app, /PKG-005 runtime/);
  assert.match(app, /PKG-006 adapter/ );
  assert.match(app, /fetch\(PLAYER_API\+"\/api\/player\/command"/);
  assert.match(app, /Authorization":"Bearer "\+playerCredential/);
  assert.match(app, /fetch\(PLAYER_API\+"\/api\/player\/bootstrap"/);
  assert.match(app, /let playerCredential=null/);
});


test("BP16 investigation register calls the existing authenticated player command", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  assert.ok(app.includes('else if(p==="investigations")'));
  assert.ok(app.includes('body:JSON.stringify({command_text:"investigation list"})'));
  assert.ok(app.includes('if(p==="investigations"){$("investigation-refresh").onclick=loadInvestigations}'));
  assert.ok(app.includes('if(!playerCredential){status.textContent="Sign in through the player console first."'));
});

test("BP23 exhibit register calls the existing authenticated evidence command", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  assert.ok(app.includes('else if(p==="evidence")'));
  assert.ok(app.includes('body:JSON.stringify({command_text:"evidence list"})'));
  assert.ok(app.includes('if(p==="evidence"){$("evidence-refresh").onclick=loadEvidence}'));
  assert.ok(app.includes('id="evidence-refresh"'));
  assert.ok(app.includes('id="evidence-results"'));
});

test("BP24 forensic examination register calls the existing authenticated forensics command", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  assert.ok(app.includes('else if(p==="forensics")'));
  assert.ok(app.includes('body:JSON.stringify({command_text:"forensics list"})'));
  assert.ok(app.includes('if(p==="forensics"){$("forensics-refresh").onclick=loadForensics}'));
  assert.ok(app.includes('id="forensics-refresh"'));
  assert.ok(app.includes('id="forensics-results"'));
});

test("BP40 player workspaces expose live panels backed by existing runtime commands", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  for (const workspace of ["operations","cases","people","evidence-scenes","department","legal-custody","resources-finance","reports-notifications","system-status"]) {
    assert.ok(app.includes('PLAYER_WORKSPACE_PANELS["'+workspace+'"]'), workspace+" route");
  }
  for (const command of ["dispatch","investigation list","interview list","surveillance list","intelligence list","profile","career","hr list","scene list","evidence list","forensics list","chief status","governance list","standards list","training list","arrest list","custody list","legal list","court list","corrections list","finance list","academy overview","academy schools","status","workspaces","where","help"]) {
    assert.ok(app.includes('["'+command+'"'), "missing existing runtime command "+command);
  }
  assert.ok(app.includes('data-workspace-command'));
  assert.ok(app.includes('runWorkspaceCommand(b.dataset.workspaceCommand,b.dataset.workspaceOutput)'));
  assert.ok(app.includes('body:JSON.stringify({command_text:command})'));
});

test("BP40 pins every operational workspace and preserves its owning blueprint context", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  for (const route of ["operations","cases","people","evidence-scenes","department","legal-custody","resources-finance","reports-notifications","system-status"]) {
    assert.ok(app.includes('["'+route+'"'), "workspace is pinned: "+route);
    assert.ok(app.includes(route+':"BP') || app.includes('"'+route+'":"BP'), "workspace has owning BP context: "+route);
  }
});

test("BP40 asks before consequential game commands and preserves cancellation", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  assert.ok(app.includes("function requiresGameplayConfirmation(raw)"));
  assert.ok(app.includes('window.confirm("Send this command to the game runtime?\\n\\n"+raw+"\\n\\nIt may change simulation records or runtime state.")'));
  assert.ok(app.includes("Cancelled. No game command was sent."));
  assert.ok(app.includes('training:["list","show"]'));
  assert.ok(app.includes('if(token==="start"||token==="pause"||token==="resume"||token==="quit"||token==="recruit")return true'));
});

test("BP40 runtime result panels preserve long text and expose accessible controls", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const css = fs.readFileSync(require("node:path").join(__dirname, "..", "styles.css"), "utf8");
  assert.ok(app.includes('aria-label="Load \'+esc(item[1])'));
  assert.ok(app.includes('aria-controls="workspace-result-'));
  assert.ok(app.includes('<pre tabindex="0" id="workspace-result-'));
  assert.ok(app.includes('aria-live="polite"'));
  assert.ok(css.includes('.terminal-output{max-height:560px;overflow:auto;white-space:pre-wrap;overflow-wrap:anywhere'));
});

test("BP40 routes BP41 correspondence through the authenticated player runtime", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  assert.ok(app.includes('function bp41InboxPage()'));
  assert.ok(app.includes('async function bp41Command(command)'));
  assert.ok(app.includes('fetch(PLAYER_API+"/api/player/command"'));
  assert.ok(app.includes('"reports-notifications":{title:"Messages and reports"'));
});

test("BP40 workspace panel executes one authenticated owner command and renders its response", async () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const start = app.indexOf("async function runWorkspaceCommand(command,outputId){");
  const end = app.indexOf("function evidencePage(){", start);
  assert.ok(start >= 0 && end > start);
  const output = {textContent:""};
  const status = {textContent:""};
  const requests = [];
  const ctx = {
    $: id => id === "workspace-result-evidence-scenes-1" ? output : null,
    document: {getElementById: id => id === "workspace-status-evidence-scenes-1" ? status : null},
    PLAYER_API: "https://saltwater-player-api.onrender.com",
    renderPagedText: (target,status,text) => { target.textContent=text; },
    fetch: async (url, options) => {
      requests.push({url,options});
      return {ok:true,json:async()=>({ok:true,message:"EXHIBIT-001 | SEALED | Evidence store"})};
    }
  };
  vm.createContext(ctx);
  vm.runInContext("let playerCredential=null;\n"+app.slice(start,end)+"\nfunction setTestCredential(value){playerCredential=value;}",ctx);
  ctx.setTestCredential("test-session-credential");
  await ctx.runWorkspaceCommand("evidence list","workspace-result-evidence-scenes-1");
  assert.equal(requests.length,1);
  assert.equal(requests[0].options.headers.Authorization,"Bearer test-session-credential");
  assert.deepEqual(JSON.parse(requests[0].options.body),{command_text:"evidence list"});
  assert.match(output.textContent,/EXHIBIT-001/);
  assert.match(status.textContent,/Source command: evidence list/);
  assert.match(status.textContent,/Retrieved .* UTC/);
});

test("BP40 paginates long runtime responses without dropping lines", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  const start = app.indexOf("const OUTPUT_PAGE_SIZE=40;");
  const end = app.indexOf("const PLAYER_WORKSPACE_PANELS=", start);
  assert.ok(start >= 0 && end > start);
  const previous = {}, next = {};
  const pagination = {
    innerHTML:"",
    querySelector: selector => selector.includes("prev") ? previous : next
  };
  const output = {id:"long-output",textContent:""};
  const status = {textContent:"Loaded"};
  const ctx = {document:{getElementById:()=>pagination}};
  vm.createContext(ctx);
  vm.runInContext(app.slice(start,end),ctx);
  const lines = Array.from({length:81},(_,i)=>"Record "+(i+1));
  ctx.renderPagedText(output,status,lines.join("\n"));
  assert.match(pagination.innerHTML,/Page 1 of 3/);
  assert.match(output.textContent,/Record 1/);
  assert.match(output.textContent,/Record 40/);
  assert.doesNotMatch(output.textContent,/Record 41/);
  next.onclick();
  assert.match(pagination.innerHTML,/Page 2 of 3/);
  assert.match(output.textContent,/Record 41/);
  assert.match(output.textContent,/Record 80/);
  previous.onclick();
  assert.match(pagination.innerHTML,/Page 1 of 3/);
  assert.match(output.textContent,/Record 1/);
  assert.match(status.textContent,/Page 1 of 3/);
});

test("BP40 workspace results provide a direct path to exact-ID record inspection", () => {
  const app = fs.readFileSync(require("node:path").join(__dirname, "..", "app.js"), "utf8");
  assert.ok(app.includes('data-go="console">Open Player command console'));
  assert.ok(app.includes("Use the exact stable ID returned by a register with its owning domain show command"));
  assert.ok(app.includes("The interface never guesses a target or invents missing details."));
});
