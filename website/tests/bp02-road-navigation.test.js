const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const app = fs.readFileSync(path.join(__dirname, "..", "app.js"), "utf8");
const html = fs.readFileSync(path.join(__dirname, "..", "index.html"), "utf8");

test("map clicks alternate canonical BP02 junctions between Point A and Point B", () => {
  assert.match(app, /let selectedRecord=null,attached=false,endpointSelection="origin"/);
  assert.match(app, /endpointSelection==="origin"\?origin:destination/);
  assert.match(app, /endpointSelection=endpointSelection==="origin"\?"destination":"origin"/);
  assert.match(app, /target\.value=id/);
  assert.match(app, /routeForm\.addEventListener\("reset",\(\)=>\{endpointSelection="origin";\}\)/);
});

test("map preview and saved position use the authenticated player API", () => {
  assert.match(app, /\/api\/player\/road-navigation\/preview/);
  assert.match(app, /\/api\/player\/road-navigation\/position/);
  assert.match(app, /Authorization":"Bearer "\+playerCredential/);
  assert.match(app, /movement_started/);
  assert.match(html, /id="road-navigation-form"/);
});
