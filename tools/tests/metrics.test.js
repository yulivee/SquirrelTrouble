const test = require("node:test");
const assert = require("node:assert/strict");
const { parseLcov, scoreFunctions } = require("../../scripts/check-crap.js");
const { countBranches, summarize } = require("../../scripts/collect-metrics.js");
const { instrument, toLcov } = require("../../scripts/branch-coverage.js");

const FILE = "squirrel_madness/scripts/a.lua";

test("the coverage includes the lines and branches of functions that no test calls", () => {
  const functions = scoreFunctions(
    [
      { file: FILE, name: "tested", complexity: 2, start: 1, end: 4 },
      { file: FILE, name: "untested", complexity: 4, start: 6, end: 11 },
    ],
    parseLcov(`SF:${FILE}\nDA:2,1\nDA:3,1\nDA:4,1\nend_of_record\n`)
  );
  const branches = toLcov([{ file: FILE, line: 2 }, { file: FILE, line: 7 }], [1, -1]);
  const metrics = summarize(countBranches(functions, branches), { passed: 12 });

  assert.equal(metrics.lineCoverage, 42.9);
  assert.equal(metrics.branchCoverage, 50);
  assert.equal(metrics.tests, 12);
  assert.equal(metrics.functions, 2);
  assert.equal(metrics.aboveLimit, 1);
  assert.deepEqual(metrics.details.map((fn) => [fn.name, fn.taken, fn.branches]), [["tested", 2, 2], ["untested", 0, 2]]);
});

test("a branch counts for the innermost function only", () => {
  const functions = [
    { file: FILE, name: "outer", start: 1, end: 9 },
    { file: FILE, name: "inner", start: 3, end: 5 },
  ];
  const branches = toLcov([{ file: FILE, line: 4 }, { file: FILE, line: 8 }], [1, 2, -2]);
  assert.deepEqual(countBranches(functions, branches).map((fn) => [fn.name, fn.taken, fn.branches]), [["outer", 2, 2], ["inner", 1, 2]]);
});

test("the instrumented code records each condition and keeps its lines", () => {
  const code = `if (a or b) and c then
  x = d or e()
elseif f then
  while true do g() end
end
repeat until not h`;
  assert.deepEqual(instrument(code, 5), {
    code: `if __branch(5, (__branch(6, __branch(7, a) or b)) and c) then
  x = __branch(8, d) or e()
elseif __branch(9, f) then
  while true do g() end
end
repeat until __branch(10, not h)`,
    lines: [1, 1, 1, 2, 3, 6],
  });
});
