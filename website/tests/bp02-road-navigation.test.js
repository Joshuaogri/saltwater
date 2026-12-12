const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const app = fs.readFileSync(path.join(__dirname, "..", "app.js"), "utf8");

test("map clicks alternate canonical BP02 junctions between Point A and Point B", () => {
  assert.match(app, /let selectedRecord=null,attached=false,endpointSelection="origin"/);
  assert.match(app, /endpointSelection==="origin"\?origin:destination/);
  assert.match(app, /endpointSelection=endpointSelection==="origin"\?"destination":"origin"/);
  assert.match(app, /target\.value=id/);
  assert.match(app, /routeForm\.addEventListener\("reset",\(\)=>\{endpointSelection="origin";\}\)/);
});

test("route preview reuses the existing authenticated player command runtime", () => {
  assert.equal(app.includes("/api/player/command"), true);
  assert.match(app, /command_text:"navigate "\+mode\+" "\+origin\+" "\+destination/);
  assert.equal(app.includes("/api/player/road-navigation/"), false);
  assert.match(app, /id="road-navigation-form"/);
  assert.match(app, /Route preview remains read-only/);
  assert.match(app, /id="road-navigation-travel"/);
  assert.match(app, /id="road-navigation-continue"/);
  assert.match(app, /id="road-navigation-stop"/);
  assert.match(app, /command_text:"travel status"/);
  assert.match(app, /command="travel start "/);
  assert.match(app, /roadTravelState.enabled/);
});
