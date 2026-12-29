const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { main } = require("../../scripts/test-coverage.js");

// Stands in for a test run: it returns `status`, and writes the coverage `written`. `old` is the coverage of an older run.
function measure(t, status, written, old = "old") {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "coverage-"));
  t.after(() => fs.rmSync(folder, { recursive: true }));
  const report = path.join(folder, "lcov.info");
  if (old) fs.writeFileSync(report, old);
  const runs = [];
  const { mock } = t.mock.method(console, "error", () => {});
  const exitCode = main({
    report,
    runTests: (args) => {
      runs.push(args);
      if (written) fs.writeFileSync(report, written);
      return status;
    },
  });
  return { exitCode, runs, report, errors: mock.calls.map(({ arguments: [line] }) => line) };
}

test("the coverage run records the lines, and still checks for unused prototype fields", (t) => {
  const { exitCode, runs, report, errors } = measure(t, 0, "new");
  assert.deepEqual([exitCode, errors], [0, []]);
  assert.deepEqual(runs, [["run", "--factorio-args=--check-unused-prototype-data", "--factorio-args=--enable-unsafe-lua-debug-api"]]);
  assert.equal(fs.readFileSync(report, "utf8"), "new");
});

test("the first coverage run needs no older one", (t) => {
  assert.equal(measure(t, 0, "new", null).exitCode, 0);
});

test("a run that writes no coverage is a failure, also when an older run wrote some", (t) => {
  const { exitCode, report, errors } = measure(t, 0);
  assert.equal(exitCode, 1);
  assert.deepEqual(errors, [`Error: the test run wrote no coverage to ${report}`]);
});

test("the coverage run keeps the exit code of failed tests, and leaves no old coverage behind", (t) => {
  const { exitCode, report, errors } = measure(t, 3);
  assert.deepEqual([exitCode, errors], [3, []]);
  assert.equal(fs.existsSync(report), false);
});
