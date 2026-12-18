import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const source = readFileSync(new URL("../src/runtime-kernel.ts", import.meta.url), "utf8");

test("player road movement uses the canonical BP03 movement writer and table", () => {
  assert.match(source, /sw_bp03\.record_person_movement\(/);
  assert.match(source, /FROM sw_bp03\.person_movement WHERE person_id=\$1 AND source_ref=\$2/);
  assert.doesNotMatch(source, /sw_people\./);
});
