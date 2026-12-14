const test = require("node:test");
const assert = require("node:assert/strict");
const { gzipSync } = require("node:zlib");
const { createHash } = require("node:crypto");
const { __test } = require("../api/bp04-search.js");

function doc(datasetId, tables) {
  return { metadata: { dataset_id: datasetId }, storage_format: "textual_json_columnar_v1", tables };
}
function table(columns, rows) { return { columns, rows }; }

function fixtures() {
  const property = doc("SW-PROPERTY-WORLD-V1", {
    properties: table(["property_id","address_id","primary_use","secret_internal"], [["P-1","A-1","Residential","never expose"]]),
    addresses: table(["address_id","property_id","address_label","street_name","postcode"], [["A-1","P-1","11 North Coast Road","North Coast Road","SW-01 1AA"]]),
    buildings: table(["building_id","property_id","building_use"], [["B-1","P-1","Residential"]]),
    premises: table(["premises_id","property_id","building_id","primary_function"], [["PR-1","P-1","B-1","Dwelling"]]),
    units: table(["unit_id","property_id","building_id","premises_id","unit_locator","primary_use"], [["U-1","P-1","B-1","PR-1","Flat 2","Residential"]]),
    access_points: table(["access_point_id","property_id","building_id","access_type"], [["AP-1","P-1","B-1","Main entrance"]])
  });
  const business = doc("SW-BUSINESS-REGISTRY-V1", {
    businesses: table(["business_id","registered_name","trading_name","sector"], [["BIZ-1","Harbour Finance Limited","Harbour Finance","Financial services"]]),
    establishments: table(["establishment_id","business_id","establishment_name","property_id"], [["EST-1","BIZ-1","Harbour Finance HQ","P-1"]])
  });
  return { property, business };
}

test("normalise folds case, accents and punctuation", () => {
  assert.equal(__test.normalise("  HÁRBŌUR-Finance! "), "harbour finance");
});

test("decodeDataset verifies checksum, identity and columnar format", () => {
  const payload = gzipSync(Buffer.from(JSON.stringify(doc("SW-PROPERTY-WORLD-V1", { properties: table(["property_id"], [["P-1"]]) }))));
  const digest = createHash("sha256").update(payload).digest("hex");
  const decoded = __test.decodeDataset({ compressed_payload: payload, source_sha256: digest }, "SW-PROPERTY-WORLD-V1");
  assert.equal(decoded.tables.properties.rows.length, 1);
  assert.throws(() => __test.decodeDataset({ compressed_payload: payload, source_sha256: "0".repeat(64) }, "SW-PROPERTY-WORLD-V1"), /checksum mismatch/);
  assert.throws(() => __test.decodeDataset({ compressed_payload: payload, source_sha256: digest }, "SW-BUSINESS-REGISTRY-V1"), /identity or format mismatch/);
});

test("collectionRows rejects malformed source row widths", () => {
  assert.throws(() => __test.collectionRows(doc("X", { bad: table(["a","b"], [["only-one"]]) }), "bad"), /Malformed BP04 source row/);
});

test("buildIndex indexes core property and business records with safe field allowlists", () => {
  const { property, business } = fixtures();
  const records = __test.buildIndex({ property, business }, { property: "a".repeat(64), business: "b".repeat(64) });
  assert.equal(records.address[0].title, "11 North Coast Road");
  assert.equal(records.business[0].title, "Harbour Finance Limited");
  assert.equal(records.unit[0].id, "U-1");
  assert.equal(records.establishment[0].detail.business_id, "BIZ-1");
  assert.equal(Object.hasOwn(records.property[0].detail, "secret_internal"), false);
  assert.equal(records.address[0].source_sha256, "a".repeat(64));
});

test("bigram postings find a partial multiword match", () => {
  const { property, business } = fixtures();
  const records = __test.buildIndex({ property, business }, { property: "a".repeat(64), business: "b".repeat(64) });
  const postings = __test.buildPostings(records);
  const grams = ["no","or","rt","th","h "," c","co","oa","as","st"];
  const candidateSets = grams.map(g => postings.address.get(g));
  assert.ok(candidateSets.every(Boolean));
  const ids = [...candidateSets[0]].filter(id => candidateSets.every(set => set.has(id)));
  assert.deepEqual(ids, ["A-1"]);
  assert.ok(records.address[0].haystack.includes(__test.normalise("North Coast")));
});

test("buildIndex rejects duplicate canonical source IDs", () => {
  const { property, business } = fixtures();
  property.tables.addresses.rows.push(["A-1","P-1","Duplicate address","Duplicate Road","SW-01 1AA"]);
  assert.throws(() => __test.buildIndex({ property, business }, { property: "a".repeat(64), business: "b".repeat(64) }), /Missing or duplicate BP04 identity/);
});
