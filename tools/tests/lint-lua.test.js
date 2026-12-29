const test = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const { main } = require("../../scripts/lint-lua.js");

// Runs both checks with the given results, in the order of their start.
function lint(t, ...results) {
  const started = [];
  const { mock } = t.mock.method(console, "error", () => {});
  const exitCode = main((command, args, options) => {
    started.push([command, args, options]);
    return results[started.length - 1];
  });
  return { exitCode, started, errors: mock.calls.map(({ arguments: [line] }) => line) };
}

test("the lint runs our own rules and luacheck in the root of the repository", (t) => {
  const { exitCode, started, errors } = lint(t, { status: 0 }, { status: 0 });
  assert.deepEqual([exitCode, errors], [0, []]);
  const options = { cwd: path.join(__dirname, "../.."), stdio: "inherit" };
  assert.deepEqual(started, [
    [process.execPath, ["scripts/check-lua-rules.js"], options],
    ["bash", ["scripts/check-lua.sh", "lint"], options],
  ]);
});

test("the lint fails when one of the checks fails, and still runs the other one", (t) => {
  for (const results of [[{ status: 1 }, { status: 0 }], [{ status: 0 }, { status: 2 }]]) {
    const { exitCode, started, errors } = lint(t, ...results);
    assert.deepEqual([exitCode, started.length, errors], [1, 2, []]);
    t.mock.restoreAll();
  }
});

test("the lint fails and says why when a check cannot start", (t) => {
  const { exitCode, errors } = lint(t, { status: 0 }, { status: null, error: new Error("spawnSync bash ENOENT") });
  assert.equal(exitCode, 1);
  assert.deepEqual(errors, ["Error: cannot run bash: spawnSync bash ENOENT"]);
});
