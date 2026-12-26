import test from "node:test";
import assert from "node:assert/strict";
import { HyperdriveSqlExecutor } from "../.test-build/hyperdrive-database.js";

function fakeFactory(log, behavior = {}) {
  return () => ({
    async connect() { log.push("connect"); },
    async query(sql, parameters = []) {
      log.push({ sql, parameters });
      if (behavior.queryError && sql === behavior.queryError.sql) throw behavior.queryError.error;
      return { rows: behavior.rows ?? [{ value: 7 }] };
    },
    async end() { log.push("end"); }
  });
}

test("query connects, forwards SQL and parameters, and closes the client", async () => {
  const log = [];
  const db = new HyperdriveSqlExecutor(
    { connectionString: "postgres://test" },
    fakeFactory(log)
  );
  const result = await db.query("select $1", [7]);
  assert.deepEqual(result.rows, [{ value: 7 }]);
  assert.deepEqual(log, ["connect", { sql: "select $1", parameters: [7] }, "end"]);
});

test("query closes the client when SQL fails", async () => {
  const log = [];
  const failure = new Error("query failed");
  const db = new HyperdriveSqlExecutor(
    { connectionString: "postgres://test" },
    fakeFactory(log, { queryError: { sql: "select broken", error: failure } })
  );
  await assert.rejects(db.query("select broken"), failure);
  assert.deepEqual(log, ["connect", { sql: "select broken", parameters: [] }, "end"]);
});

test("transaction commits after the callback succeeds", async () => {
  const log = [];
  const db = new HyperdriveSqlExecutor(
    { connectionString: "postgres://test" },
    fakeFactory(log)
  );
  const value = await db.transaction(async tx => {
    const result = await tx.query("select 1");
    return result.rows[0].value;
  });
  assert.equal(value, 7);
  assert.deepEqual(log, [
    "connect",
    { sql: "BEGIN", parameters: [] },
    { sql: "select 1", parameters: [] },
    { sql: "COMMIT", parameters: [] },
    "end"
  ]);
});

test("transaction rolls back and closes the client when the callback fails", async () => {
  const log = [];
  const failure = new Error("operation failed");
  const db = new HyperdriveSqlExecutor(
    { connectionString: "postgres://test" },
    fakeFactory(log)
  );
  await assert.rejects(db.transaction(async () => { throw failure; }), failure);
  assert.deepEqual(log, [
    "connect",
    { sql: "BEGIN", parameters: [] },
    { sql: "ROLLBACK", parameters: [] },
    "end"
  ]);
});

test("rejects an absent Hyperdrive connection string", () => {
  assert.throws(() => new HyperdriveSqlExecutor({ connectionString: "" }), /not configured/);
});
