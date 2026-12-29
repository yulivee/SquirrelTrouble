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
    { file: FILE, name: "inner", start: 4, end: 5 },
  ];
  const branches = toLcov([{ file: FILE, line: 4 }, { file: FILE, line: 8 }], [1, 2, -2]);
  const count = (list) => countBranches(list, branches).map((fn) => [fn.name, fn.taken, fn.branches]);
  assert.deepEqual(count(functions), [["outer", 2, 2], ["inner", 1, 2]]);
  assert.deepEqual(count(functions.toReversed()), [["inner", 1, 2], ["outer", 2, 2]]);
});

test("a branch outside of all functions or in another file counts for no function", () => {
  const functions = [{ file: FILE, name: "run", start: 3, end: 5 }];
  const branches = toLcov([2, 3, 5, 6].map((line) => ({ file: FILE, line })).concat({ file: "squirrel_madness/scripts/b.lua", line: 4 }), [1, 2, 3, 4, 5]);
  assert.deepEqual(countBranches(functions, branches).map((fn) => [fn.taken, fn.branches]), [[2, 4]]);
});

test("only the rows of branches count as branches", () => {
  const report = `SF:${FILE}\nDA:4,1\nBRDA:4,1,0,1\nLF:4\nend_of_record\n`;
  assert.equal(countBranches([{ file: FILE, name: "run", start: 1, end: 9 }], report)[0].branches, 1);
});

test("the totals add up all functions, and the details name the file without the folder of the scripts", () => {
  const fn = { file: FILE, complexity: 3, lines: 4, hit: 3, branches: 2, taken: 1 };
  const functions = [{ name: "bad", start: 7, crap: 15.1 }, { name: "at the limit", start: 1, crap: 15 }, { name: "good", start: 4, crap: 3 }];
  const metrics = summarize(functions.map((values) => ({ ...fn, ...values })), { passed: 1 });
  assert.deepEqual([metrics.lineCoverage, metrics.branchCoverage, metrics.limit, metrics.aboveLimit], [75, 50, 15, 1]);
  assert.deepEqual(metrics.details[0], { name: "bad", file: "a.lua", line: 7, complexity: 3, crap: 15.1, lines: 4, hit: 3, branches: 2, taken: 1 });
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
