const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { main, summarize } = require("../../scripts/mutation-results.js");

const FILE = "squirrel_madness/scripts/a.lua";
const CODE = "local function f(a)\n  if a == nil then return nil end\n  return a + 1\nend\n";

function mutant(category, line, column, original, replacement) {
  return { id: `${line}${column}${replacement}`, file: FILE, operator: "op", line, column, original, replacement, category, reason: null };
}

function run(...results) {
  return summarize({ results }, CODE, FILE, "abc");
}

test("a survivor is stored with its change and the code of its line, in the order of the file", () => {
  const { survivors } = run(mutant("survived", 3, 12, "+", "-"), mutant("killed", 3, 12, "+", "*"), mutant("survived", 2, 8, "==", "<="));

  assert.deepEqual(survivors, [
    { line: 2, column: 8, code: "if a == nil then return nil end", operator: "op", original: "==", replacement: "<=" },
    { line: 3, column: 12, code: "return a + 1", operator: "op", original: "+", replacement: "-" },
  ]);
});

test("a change of nil to nil counts neither for the score nor as a survivor", () => {
  const results = run(mutant("survived", 2, 27, "nil", "nil"), mutant("survived", 2, 8, "==", "<="), mutant("killed", 3, 12, "+", "-"));

  assert.equal(results.score, 50);
  assert.equal(results.mutants, 2);
  assert.equal(results.noticed, 1);
  assert.equal(results.survivors.length, 1);
});

test("a change that makes the tests hang counts as noticed", () => {
  const results = run(mutant("timed_out", 3, 12, "+", "-"), mutant("killed", 3, 12, "+", "*"));

  assert.equal(results.score, 100);
  assert.equal(results.timedOut, 1);
});

test("a score just below the target is not rounded up to it", () => {
  const noticed = Array.from({ length: 1999 }, (_, column) => mutant("killed", 3, column, "+", "-"));
  const missed = Array.from({ length: 501 }, (_, column) => mutant("survived", 2, column, "==", "<="));

  assert.equal(run(...noticed, ...missed).score, 79.9);
});

test("a change that could not be tested is an error", () => {
  assert.throws(() => run(mutant("error", 3, 12, "+", "-")), /line 3: no result/);
});

test("the results hold the line of each change that counts", () => {
  const { mutantLines } = run(mutant("killed", 3, 12, "+", "-"), mutant("survived", 2, 8, "==", "<="), mutant("survived", 2, 27, "nil", "nil"));
  assert.deepEqual(mutantLines, [2, 3]);
});

test("the command writes the results to a file and prints the score", (t) => {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "mutation-results-"));
  t.after(() => fs.rmSync(folder, { recursive: true }));
  const [report, file, results] = ["report.json", "a.lua", "results.json"].map((name) => path.join(folder, name));
  const mutants = [mutant("killed", 3, 12, "+", "-"), mutant("survived", 2, 8, "==", "<=")];
  fs.writeFileSync(report, JSON.stringify({ results: mutants }));
  fs.writeFileSync(file, CODE);
  const output = [];
  main([report, file, "abc", results], { log: (text) => output.push(text) });

  assert.deepEqual(output, ["Mutation score: 50 % (1 of 2 changes noticed, 0 by a timeout)"]);
  assert.equal(fs.readFileSync(results, "utf8"), `${JSON.stringify(summarize({ results: mutants }, CODE, file, "abc"), null, 2)}\n`);
});

test("the results name the file and the commit", () => {
  const { file, commit } = run(mutant("killed", 3, 12, "+", "-"));
  assert.deepEqual([file, commit], [FILE, "abc"]);
});

test("survivors in the same line are sorted by their column, and then by their id", () => {
  const survivors = [[12, "c"], [8, "b"], [12, "a"], [12, "b"]].map(([column, id]) => ({ ...mutant("survived", 3, column, "+", id), id }));
  assert.deepEqual(run(...survivors).survivors.map(({ column, replacement }) => [column, replacement]), [[8, "b"], [12, "a"], [12, "b"], [12, "c"]]);
});

test("a script without anything to change has the full score", () => {
  assert.equal(run().score, 100);
});
