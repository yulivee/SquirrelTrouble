const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { parseLcov, measureFunctions, scoreFunctions, compareWithBaseline, scoreMod, check, main } = require("../../scripts/check-crap.js");

const FILE = "squirrel_madness/scripts/a.lua";

function fn(name, complexity, start, end) {
  return { file: FILE, name, complexity, start, end };
}

function score(functions, lines) {
  const lcov = `SF:${FILE}\n${lines.map(([line, hits]) => `DA:${line},${hits}`).join("\n")}\nend_of_record\n`;
  return scoreFunctions(functions, parseLcov(lcov));
}

test("the coverage has the hits of each line, and nothing else from the report", () => {
  const report = "TN:\nSF:a.lua\nDA:2,7\nBRDA:2,1,0,1\nDA:3,0\nLF:2\nLH:1\nend_of_record\nSF:b.lua\nDA:1,1\nend_of_record\n";
  assert.deepEqual(parseLcov(report), { "a.lua": new Map([[2, 7], [3, 0]]), "b.lua": new Map([[1, 1]]) });
});

test("complexity counts branches, loops, and logical operators per function", () => {
  const code = `
local function plain() return 1 end
function M.run(a, b)
  if a and b then return 1 elseif a or b then return 2 else return 3 end
end
M.loops = function(list)
  for _, x in ipairs(list) do while x do x = nil end end
  for i = 1, 2 do repeat i = 3 until i end
end
return { show = function(a) table.sort(a, function(l, r) return l and r end) end }
`;
  assert.deepEqual(
    measureFunctions(FILE, code).map((f) => [f.name, f.complexity, f.start, f.end]),
    [["plain", 1, 2, 2], ["M.run", 5, 3, 5], ["M.loops", 5, 6, 9], ["show", 1, 10, 10], ["(anonymous)", 2, 10, 10]]
  );
});

test("a function has the name of the variable that gets it", () => {
  const code = "local first, second = 1, function() end\nM.third = function() end\nlocal function outer() handlers[a and b] = c end";
  assert.deepEqual(measureFunctions(FILE, code).map((f) => [f.name, f.complexity]), [["second", 1], ["M.third", 1], ["outer", 2]]);
});

test("CRAP equals the complexity when every line is covered", () => {
  const [result] = score([fn("M.run", 5, 1, 4)], [[2, 1], [3, 7], [4, 1]]);
  assert.equal(result.coverage, 1);
  assert.equal(result.crap, 5);
});

test("CRAP uses the covered share of the lines", () => {
  const [result] = score([fn("M.run", 4, 1, 4)], [[2, 1], [3, 0]]);
  assert.equal(result.coverage, 0.5);
  assert.equal(result.crap, 6);
});

test("the last line of a function that returns before it does not count", () => {
  const [result] = score([fn("M.run", 5, 1, 3)], [[2, 1], [3, 0]]);
  assert.equal(result.coverage, 1);
  assert.equal(result.crap, 5);
});

test("a function without coverage data counts as not covered", () => {
  // Line 1 defines the function. It runs when the module loads, not when the function is called.
  const [result] = score([fn("M.run", 5, 1, 4)], [[1, 1]]);
  assert.equal(result.coverage, 0);
  assert.equal(result.crap, 30);
});

test("lines of an inner function do not count for the outer function", () => {
  const results = score(
    [fn("(anonymous)", 2, 3, 5), fn("M.run", 2, 1, 7)],
    [[2, 1], [4, 0], [5, 0], [7, 1]]
  );
  assert.deepEqual(results.map((r) => [r.name, r.coverage]), [["(anonymous)", 0], ["M.run", 1]]);
});

test("the line that defines an inner function belongs to the outer function", () => {
  const [outer] = score([fn("M.run", 2, 1, 7), fn("(anonymous)", 2, 3, 5)], [[2, 1], [3, 1], [4, 0], [5, 0], [6, 0]]);
  assert.deepEqual([outer.hit, outer.lines], [2, 3]);
});

test("functions that start or end in the same line keep their own lines", () => {
  const lines = [[2, 1], [3, 0], [4, 1], [5, 1]];
  const sameEnd = score([fn("outer", 1, 1, 5), fn("inner", 1, 3, 5)], lines);
  assert.deepEqual(sameEnd.map((f) => [f.name, f.hit, f.lines]), [["outer", 1, 2], ["inner", 2, 2]]);
  const sameStart = score([fn("outer", 1, 1, 5), fn("inner", 1, 1, 3)], lines);
  assert.deepEqual(sameStart.map((f) => [f.name, f.hit, f.lines]), [["outer", 2, 2], ["inner", 1, 1]]);
});

test("a function in another file does not take lines away", () => {
  const other = { ...fn("other", 1, 2, 4), file: "squirrel_madness/scripts/b.lua" };
  const [result] = score([fn("M.run", 1, 1, 5), other], [[2, 1], [3, 1], [4, 1]]);
  assert.equal(result.lines, 3);
});

test("a function in one line counts this line", () => {
  assert.deepEqual(score([fn("M.run", 1, 1, 1)], [[1, 3]]).map((f) => [f.hit, f.lines]), [[1, 1]]);
  assert.deepEqual(score([fn("M.run", 1, 1, 1)], []).map((f) => [f.hit, f.lines]), [[0, 1]]);
});

test("a function in one line does not count the lines before it", () => {
  assert.deepEqual(score([fn("M.run", 1, 3, 3)], [[1, 1], [2, 0], [3, 3], [4, 0]]).map((f) => [f.hit, f.lines]), [[1, 1]]);
});

test("an empty function that no test calls counts as not covered", () => {
  const [result] = score([fn("M.run", 1, 1, 2)], []);
  assert.deepEqual([result.lines, result.coverage, result.crap], [0, 0, 2]);
});

test("only new or worse functions above the limit are regressions", () => {
  const functions = [
    { key: "same", crap: 43 },
    { key: "worse", crap: 44 },
    { key: "better", crap: 35 },
    { key: "new", crap: 15.1 },
    { key: "at the limit", crap: 15 },
  ];
  const baseline = { same: 43, worse: 43, better: 40 };
  assert.deepEqual(compareWithBaseline(functions, baseline).regressions.map((f) => f.key), ["worse", "new"]);
});

test("a regression leaves the baseline as it is", () => {
  const functions = [{ key: "new", crap: 16 }, { key: "better", crap: 20 }];
  assert.equal(compareWithBaseline(functions, { better: 40 }).lowered, undefined);
});

test("the lowered baseline has today's scores above the limit, sorted by key", () => {
  const functions = [
    { key: "b", crap: 30 },
    { key: "shared", crap: 28 },
    { key: "shared", crap: 20 },
    { key: "a", crap: 16 },
    { key: "good now", crap: 12 },
  ];
  const { regressions, lowered } = compareWithBaseline(functions, { b: 40, shared: 28, a: 16, "good now": 50, removed: 90 });
  assert.deepEqual(regressions, []);
  assert.equal(JSON.stringify(lowered), '{"a":16,"b":30,"shared":28}');
});

// Creates a mod with the given files, and the coverage of its last test run.
function modWith(t, files, report) {
  const root = tempFolder(t);
  for (const [name, code] of Object.entries(files)) {
    const file = path.join(root, "squirrel_madness/scripts", name);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, code);
  }
  const lcov = path.join(root, "lcov.info");
  fs.writeFileSync(lcov, report);
  return [root, lcov];
}

function tempFolder(t) {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "crap-"));
  t.after(() => fs.rmSync(folder, { recursive: true }));
  return folder;
}

test("the scores of the mod cover the Lua files in all folders, the highest score first", (t) => {
  const mod = modWith(t, {
    "a.lua": "function M.good(x)\n  return x and 1\nend\n",
    "sub/b.lua": "function M.bad(x)\n  return x and 1\nend\nfunction M.best()\n  return 1\nend\n",
    "tests.lua": "function M.test() end\n",
    "notes.txt": "no Lua code",
  }, `SF:${FILE}\nDA:2,1\nend_of_record\nSF:squirrel_madness/scripts/sub/b.lua\nDA:5,1\nend_of_record\n`);
  assert.deepEqual(scoreMod(...mod).map((f) => [f.key, f.crap]), [
    ["squirrel_madness/scripts/sub/b.lua:M.bad", 6],
    [`${FILE}:M.good`, 2],
    ["squirrel_madness/scripts/sub/b.lua:M.best", 1],
  ]);
});

test("a report without coverage is an error, and does not count as a mod without tests", (t) => {
  assert.throws(() => scoreMod(...modWith(t, { "a.lua": "function M.run() end" }, "")), /No coverage data in .*lcov\.info/);
});

test("a mod without functions is an error", (t) => {
  assert.throws(() => scoreMod(...modWith(t, { "a.lua": "return 1" }, `SF:${FILE}\nDA:1,1\n`)), /Found no functions/);
});

// Checks the functions against a baseline file. `read` returns the text of this file after the check.
function checkWith(t, functions, baseline, options) {
  const baselineFile = path.join(tempFolder(t), "baseline.json");
  fs.writeFileSync(baselineFile, JSON.stringify(baseline));
  return { ...check(functions, { baselineFile, ...options }), read: () => fs.readFileSync(baselineFile, "utf8") };
}

const scored = (name, crap) => ({ ...fn(name, 5, 12, 20), key: `${FILE}:${name}`, coverage: 0.256, crap });

test("the report shows the score, the complexity, the coverage, and the place of a function", (t) => {
  const { passed, lines } = checkWith(t, [scored("M.run", 15)], {});
  assert.equal(passed, true);
  assert.deepEqual(lines, [
    "  CRAP   CC   Cov  Function",
    "  15.0    5   26%  M.run (squirrel_madness/scripts/a.lua:12)",
    "CRAP check: 1 functions, 0 new or worse above 15",
  ]);
});

test("the report shows only the first 15 functions, and counts all of them", (t) => {
  const { lines } = checkWith(t, Array.from({ length: 20 }, (_, i) => scored(`f${i}`, 1)), {});
  assert.equal(lines.length, 17);
  assert.match(lines[15], /f14 /);
  assert.match(lines[16], /^CRAP check: 20 functions/);
});

test("the check fails for each function that is new or worse, and names its place", (t) => {
  const { passed, lines } = checkWith(t, [scored("M.new", 30), scored("M.old", 20.5)], { [`${FILE}:M.old`]: 21 });
  assert.equal(passed, false);
  assert.deepEqual(lines.slice(3), [
    "squirrel_madness/scripts/a.lua:12: CRAP score of M.new is 30, limit 15. Add tests or make the function simpler.",
    "CRAP check: 2 functions, 1 new or worse above 15",
    "Moved or renamed an old function? Change its entry in tools/crap-baseline.json and keep the score.",
  ]);
});

test("GitHub Actions gets a message that it shows at the line of the function", (t) => {
  const { lines } = checkWith(t, [scored("M.new", 30)], {}, { onGitHub: true });
  assert.equal(
    lines[2],
    "::error file=squirrel_madness/scripts/a.lua,line=12::CRAP score of M.new is 30, limit 15. Add tests or make the function simpler."
  );
});

test("without a baseline, every function above the limit fails, and nothing points to the baseline", () => {
  const { passed, lines } = check([scored("run", 15.1), scored("main", 15)], { baselineFile: null });
  assert.equal(passed, false);
  assert.equal(lines.length, 5);
  assert.match(lines[3], /CRAP score of run is 15\.1/);
  assert.equal(lines[4], "CRAP check: 2 functions, 1 new or worse above 15");
});

test("the check alone does not change the baseline", (t) => {
  const baseline = { [`${FILE}:M.old`]: 40 };
  const { passed, read } = checkWith(t, [scored("M.old", 20)], baseline);
  assert.equal(passed, true);
  assert.equal(read(), JSON.stringify(baseline));
});

test("the command prints the report, and its exit code says whether the check passed", (t) => {
  const [root, lcov] = modWith(t, { "a.lua": "function M.bad(x)\n  return x and 1 or 2 or 3 or 4\nend\n" }, `SF:${FILE}\nDA:2,0\n`);
  const baselineFile = path.join(root, "baseline.json");
  fs.writeFileSync(baselineFile, JSON.stringify({ [`${FILE}:M.bad`]: 40 }));
  const run = (args, onGitHub) => {
    const output = [];
    const exitCode = main(args, { root, lcov, baselineFile, onGitHub, out: { log: (text) => output.push(text) } });
    return { exitCode, output: output.join("\n") };
  };

  const passed = run([]);
  assert.equal(passed.exitCode, 0);
  assert.match(passed.output, /^  CRAP .*\n  30\.0 .*M\.bad.*\nCRAP check: 1 functions, 0 new or worse above 15$/);
  assert.equal(JSON.parse(fs.readFileSync(baselineFile, "utf8"))[`${FILE}:M.bad`], 40);

  assert.equal(run(["--update-baseline"]).exitCode, 0);
  assert.equal(JSON.parse(fs.readFileSync(baselineFile, "utf8"))[`${FILE}:M.bad`], 30);

  fs.writeFileSync(baselineFile, "{}");
  assert.equal(run([]).exitCode, 1);
  assert.match(run([], "true").output, /\n::error file=/);
});

test("the update writes the lower scores, one in each line", (t) => {
  const { passed, lines, read } = checkWith(t, [scored("M.old", 20)], { [`${FILE}:M.old`]: 40, removed: 90 }, { update: true });
  assert.equal(passed, true);
  assert.match(lines.at(-1), /^Wrote 1 function\(s\) to .*baseline\.json$/);
  assert.equal(read(), `{\n  "${FILE}:M.old": 20\n}\n`);
});

test("the update refuses when a function is new or worse", (t) => {
  const baseline = { [`${FILE}:M.old`]: 40 };
  const { passed, lines, read } = checkWith(t, [scored("M.new", 30), scored("M.old", 20)], baseline, { update: true });
  assert.equal(passed, false);
  assert.equal(lines.at(-1), "The baseline was not changed.");
  assert.equal(read(), JSON.stringify(baseline));
});
