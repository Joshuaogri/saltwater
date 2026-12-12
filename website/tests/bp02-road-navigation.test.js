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

test("route preview reuses the existing authenticated player command runtime", () => {
  assert.match(app, /PLAYER_API\+"\\/api\\/player\\/command"/);
  assert.match(app, /command_text:"navigate "\+mode\+" "\+origin\+" "\+destination/);
  assert.doesNotMatch(app, /\\/api\\/player\\/road-navigation\\//);
  assert.match(app, /id="road-navigation-form"/);
  assert.match(app, /Route preview remains read-only/);
});
