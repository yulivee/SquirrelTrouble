const test = require("node:test");
const assert = require("node:assert/strict");
const { parseLcov, scoreFunctions } = require("../../scripts/check-crap.js");
const { summarize } = require("../../scripts/collect-metrics.js");

const FILE = "squirrel_madness/scripts/a.lua";

test("the coverage includes the lines of functions that no test calls", () => {
  const functions = scoreFunctions(
    [
      { file: FILE, name: "tested", complexity: 2, start: 1, end: 4 },
      { file: FILE, name: "untested", complexity: 4, start: 6, end: 11 },
    ],
    parseLcov(`SF:${FILE}\nDA:2,1\nDA:3,1\nDA:4,1\nend_of_record\n`)
  );
  const metrics = summarize(functions, { passed: 12 });

  assert.equal(metrics.coverage, 37.5);
  assert.equal(metrics.tests, 12);
  assert.equal(metrics.functions, 2);
  assert.equal(metrics.aboveLimit, 1);
});
