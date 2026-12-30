const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const website = path.join(__dirname, "..");
const app = fs.readFileSync(path.join(website, "app.js"), "utf8");
const indexPath = path.join(website, "assets", "city-explorer-index.json");

test("live City Explorer index contains the accepted BP02 release and all canonical categories", () => {
  const index = JSON.parse(fs.readFileSync(indexPath, "utf8"));
  assert.equal(index.release_id, "SW-BP02-OPERATIONAL-GEOGRAPHY-V1");
  assert.equal(index.road_graph_version, "SW-GEO-V1");
  assert.match(index.package_sha256, /^[a-f0-9]{64}$/);
  for (const hash of Object.values(index.source_hashes)) assert.match(hash, /^[a-f0-9]{64}$/);
  for (const [key, expected] of Object.entries({ districts: 8, neighbourhoods: 24, roads: 42, landmarks: 18 })) {
    assert.ok(Array.isArray(index.categories[key]), key + " must be an array");
    assert.equal(index.categories[key].length, expected, key + " count");
    assert.equal(index.counts[key], expected, key + " declared count");
    const ids = index.categories[key].map(item => item.id);
    assert.equal(new Set(ids).size, expected, key + " IDs must be unique");
    for (const item of index.categories[key]) {
      assert.ok(item.id && item.name, key + " entries require stable IDs and names");
    }
  }
  const districtIds = new Set(index.categories.districts.map(item => item.id));
  for (const item of index.categories.neighbourhoods) {
    assert.ok(districtIds.has(item.district_id), item.id + " must reference a canonical district");
    assert.ok(item.district_name, item.id + " must expose its district name");
  }
});

test("City Explorer loads the canonical BP02 index and exposes its four supported categories", () => {
  assert.match(app, /fetch\("\.\/assets\/city-explorer-index\.json"/);
  for (const key of ["districts", "neighbourhoods", "roads", "landmarks"]) {
    assert.ok(app.includes('["' + key + '"'), "City Explorer must render " + key);
  }
  assert.match(app, /if\(p==="map"\)\{setupUniversalLocationSearch\(\);setupCityExplorerIndex\(\);\}/);
});
