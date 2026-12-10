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
