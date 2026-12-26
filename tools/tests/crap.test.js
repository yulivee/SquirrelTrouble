const test = require("node:test");
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { parseLcov, measureFunctions, scoreFunctions, findRegressions } = require("../../scripts/check-crap.js");

const FILE = "squirrel_madness/scripts/a.lua";

function fn(name, complexity, start, end) {
  return { file: FILE, name, complexity, start, end };
}

function score(functions, lines) {
  const lcov = `SF:${FILE}\n${lines.map(([line, hits]) => `DA:${line},${hits}`).join("\n")}\nend_of_record\n`;
  return scoreFunctions(functions, parseLcov(lcov));
}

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

test("only new or worse functions above the limit are regressions", () => {
  const functions = [
    { key: "same", crap: 43 },
    { key: "worse", crap: 44 },
    { key: "better", crap: 35 },
    { key: "new", crap: 15.1 },
    { key: "at the limit", crap: 15 },
  ];
  const baseline = { same: 43, worse: 43, better: 40 };
  assert.deepEqual(findRegressions(functions, baseline).map((f) => f.key), ["worse", "new"]);
});

test("--update-baseline refuses new and worse functions and keeps the file", () => {
  const root = path.join(__dirname, "..", "..");
  const baselinePath = path.join(root, "tools", "crap-baseline.json");
  const before = fs.readFileSync(baselinePath, "utf8");
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "crap-"));
  try {
    // Covers one line only, so nearly all functions count as not tested.
    const lcovPath = path.join(folder, "lcov.info");
    fs.writeFileSync(lcovPath, "SF:squirrel_madness/scripts/storage.lua\nDA:4,1\nend_of_record\n");
    const script = path.join(root, "scripts", "check-crap.js");
    const { status, stdout } = spawnSync(process.execPath, [script, lcovPath, "--update-baseline"], { encoding: "utf8" });

    assert.equal(status, 1);
    assert.match(stdout, /squirrel_selection\.refresh/);
    assert.equal(fs.readFileSync(baselinePath, "utf8"), before);
  } finally {
    fs.writeFileSync(baselinePath, before);
    fs.rmSync(folder, { recursive: true });
  }
});
