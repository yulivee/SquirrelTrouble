const test = require("node:test");
const assert = require("node:assert/strict");
const { parseLcov, parseLizardCsv, scoreFunctions, findRegressions } = require("../../scripts/check-crap.js");

const FILE = "squirrel_madness/scripts/a.lua";

function lizardRow(name, complexity, start, end) {
  return `9,${complexity},20,1,9,"${name}@${start}-${end}@${FILE}","${FILE}","${name}","${name} a , b )",${start},${end}`;
}

function score(rows, lines) {
  const lcov = `SF:${FILE}\n${lines.map(([line, hits]) => `DA:${line},${hits}`).join("\n")}\nend_of_record\n`;
  return scoreFunctions(parseLizardCsv(rows.join("\n")), parseLcov(lcov));
}

test("CRAP equals the complexity when every line is covered", () => {
  const [result] = score([lizardRow("M.run", 5, 1, 4)], [[2, 1], [3, 7], [4, 1]]);
  assert.equal(result.coverage, 1);
  assert.equal(result.crap, 5);
});

test("CRAP uses the covered share of the lines", () => {
  const [result] = score([lizardRow("M.run", 4, 1, 3)], [[2, 1], [3, 0]]);
  assert.equal(result.coverage, 0.5);
  assert.equal(result.crap, 6);
});

test("a function without coverage data counts as not covered", () => {
  // Line 1 defines the function. It runs when the module loads, not when the function is called.
  const [result] = score([lizardRow("M.run", 5, 1, 4)], [[1, 1]]);
  assert.equal(result.coverage, 0);
  assert.equal(result.crap, 30);
});

test("lines of an inner function do not count for the outer function", () => {
  const results = score(
    [lizardRow("(anonymous)", 2, 3, 5), lizardRow("M.run", 2, 1, 7)],
    [[2, 1], [4, 0], [5, 0], [7, 1]]
  );
  assert.deepEqual(results.map((r) => [r.name, r.coverage]), [["(anonymous)", 0], ["M.run", 1]]);
});

test("only new or worse functions above the limit are regressions", () => {
  const functions = [
    { key: "same", crap: 43 },
    { key: "worse", crap: 44 },
    { key: "better", crap: 35 },
    { key: "new", crap: 31 },
    { key: "at the limit", crap: 30 },
  ];
  const baseline = { same: 43, worse: 43, better: 40 };
  assert.deepEqual(findRegressions(functions, baseline).map((f) => f.key), ["worse", "new"]);
});
