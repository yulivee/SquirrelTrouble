const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { main, measureNodeFunctions } = require("../../scripts/check-crap-node.js");

const measure = (code) => measureNodeFunctions("scripts/a.js", code);
const complexity = (body) => measure(`async function* run(a, b) { ${body} }`)[0].complexity;

test("each branch, loop, and logical operator adds one to the complexity", () => {
  const examples = {
    "return a + b;": 1,
    "if (a) b();": 2,
    "if (a) b(); else if (b) a(); else run();": 3,
    "return a ? 1 : 2;": 2,
    "for (let i = 0; i < a; i += 1) b();": 2,
    "for (const key in a) b(key);": 2,
    "for (const value of a) b(value);": 2,
    "for await (const value of a) b(value);": 2,
    "while (a) b();": 2,
    "do b(); while (a);": 2,
    "try { a(); } catch { b(); } finally { a(); }": 2,
    "switch (a) { case 1: case 2: return b; default: return a; }": 3,
    "return a && b;": 2,
    "return a || b;": 2,
    "return a ?? b;": 2,
    "a &&= b; a ||= b; a ??= b;": 4,
    "a = b; a += b;": 1,
    "return a?.b;": 2,
    "return a?.[0]?.(b).c;": 3,
  };
  for (const [body, expected] of Object.entries(examples)) assert.equal(complexity(body), expected, body);
});

test("a function has its name, its lines, and only its own branches", () => {
  const code = `#!/usr/bin/env node
if (a) b();
const plain = () => 1;
function outer(list) {
  return list.map((x) => x || 1);
}
const api = { show() { return a && b; }, hide: function () {} };
exports.run = async (a) => {
  if (a) await a;
};
class Queue {
  static #size = () => 1;
}
function withDefault(start = () => 1) {}
`;
  assert.deepEqual(measure(code), [
    { file: "scripts/a.js", name: "plain", complexity: 1, start: 3, end: 3 },
    { file: "scripts/a.js", name: "outer", complexity: 1, start: 4, end: 6 },
    { file: "scripts/a.js", name: "(anonymous)", complexity: 2, start: 5, end: 5 },
    { file: "scripts/a.js", name: "show", complexity: 2, start: 7, end: 7 },
    { file: "scripts/a.js", name: "hide", complexity: 1, start: 7, end: 7 },
    { file: "scripts/a.js", name: "exports.run", complexity: 2, start: 8, end: 10 },
    { file: "scripts/a.js", name: "#size", complexity: 1, start: 12, end: 12 },
    { file: "scripts/a.js", name: "withDefault", complexity: 1, start: 14, end: 14 },
    { file: "scripts/a.js", name: "(anonymous)", complexity: 1, start: 14, end: 14 },
  ]);
});

const COMPLEX = "function run(a) {\n  return a.b ? a?.c || a?.d || 1 : 2;\n}\n";

// Checks the given scripts. Stands in for the run of the Node tests: it returns `status`, and writes the coverage `report`.
function checkScripts(t, scripts, { report = "", status = 0, env = {} } = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "crap-node-"));
  t.after(() => fs.rmSync(root, { recursive: true }));
  fs.mkdirSync(path.join(root, "scripts"));
  for (const [file, code] of Object.entries(scripts)) fs.writeFileSync(path.join(root, file), code);

  const lines = [];
  const print = (text) => lines.push(...text.split("\n"));
  const runs = [];
  const start = (command, args, options) => {
    const destinations = args.filter((arg) => arg.startsWith("--test-reporter-destination=")).map((arg) => arg.split("=")[1]);
    runs.push({ command, args, options, lcov: destinations[0] });
    fs.writeFileSync(destinations[0], report);
    return { status };
  };
  const exitCode = main({ root, files: Object.keys(scripts), start, env, out: { log: print, error: print } });
  return { exitCode, lines, runs, root };
}

test("the check fails for a complex function without tests, and names the script, the line, and the function", (t) => {
  const { exitCode, lines } = checkScripts(t, { "scripts/a.js": COMPLEX }, { report: "SF:scripts\\a.js\nFN:1,run\nFNDA:0,run\nDA:1,1\nDA:2,0\nDA:3,0\n" });
  assert.equal(exitCode, 1);
  assert.deepEqual(lines, [
    "  CRAP   CC   Cov  Function",
    "  42.0    6    0%  run (scripts/a.js:1)",
    "scripts/a.js:1: CRAP score of run is 42, limit 15. Add tests or make the function simpler.",
    "CRAP check: 1 functions, 1 new or worse above 15",
  ]);
});

test("GitHub Actions gets a message that it shows at the line of the function", (t) => {
  const { lines } = checkScripts(t, { "scripts/a.js": COMPLEX }, { env: { GITHUB_ACTIONS: "true" } });
  assert.match(lines.at(-2), /^::error file=scripts\/a\.js,line=1::CRAP score of run is 42, limit 15\./);
});

test("the check passes when the tests cover the functions, and reports the highest score first", (t) => {
  const scripts = { "scripts/a.js": "const one = () => 1;\n", "scripts/b.js": COMPLEX };
  const report = [
    "SF:scripts/a.js", "FN:1,one", "FNDA:1,one", "DA:1,1", "end_of_record",
    "SF:scripts/b.js", "FN:1,run", "FNDA:1,run", "DA:2,1", "DA:3,1", "end_of_record", "",
  ].join("\n");
  const { exitCode, lines } = checkScripts(t, scripts, { report });
  assert.equal(exitCode, 0);
  assert.deepEqual(lines.slice(1), [
    "   6.0    6  100%  run (scripts/b.js:1)",
    "   1.0    1  100%  one (scripts/a.js:1)",
    "CRAP check: 2 functions, 0 new or worse above 15",
  ]);
});

test("a script that no test loads counts as not covered, and the report names it", (t) => {
  const scripts = { "scripts/a.js": "const one = () => 1;\n", "scripts/b.js": COMPLEX };
  const { exitCode, lines } = checkScripts(t, scripts, { report: "SF:scripts/a.js\nDA:1,1\n" });
  assert.equal(exitCode, 1);
  assert.equal(lines[0], "No test loads scripts/b.js, so its functions count as not covered.");
  assert.equal(lines[2], "  42.0    6    0%  run (scripts/b.js:1)");
});

test("the check fails without scores when a Node test fails, because the coverage is then not complete", (t) => {
  const { exitCode, lines } = checkScripts(t, { "scripts/a.js": "" }, { status: 1, report: "SF:scripts/a.js\n" });
  assert.equal(exitCode, 1);
  assert.deepEqual(lines, ["Error: the Node tests failed, so there is no coverage for the CRAP check"]);
});

test("the coverage comes from all Node tests, and covers scripts named test-*.js too", (t) => {
  const { runs: [{ command, args, options, lcov }], root } = checkScripts(t, { "scripts/a.js": "" });
  assert.equal(command, process.execPath);
  assert.deepEqual(args, [
    "--test", "--experimental-test-coverage", "--test-coverage-exclude=tools/tests/**",
    "--test-reporter=lcov", `--test-reporter-destination=${lcov}`,
    "--test-reporter=dot", "--test-reporter-destination=stdout",
    "tools/tests/*.test.js",
  ]);
  assert.deepEqual(options, { cwd: root, stdio: "inherit" });
  assert.equal(fs.existsSync(path.dirname(lcov)), false);
});

// Returns the coverage of each function, for example { run: 100 }. The report says that each line ran, because Node says so
// for the lines of an arrow function that no test calls. `calls` holds the names and hits that Node writes for each line.
function coverageOf(t, code, calls) {
  const rows = Object.entries(calls).flatMap(([line, functions]) => functions.map(([name, hits]) => ({ line, name, hits })));
  const report = [
    "SF:scripts/a.js", ...rows.map(({ line, name }) => `FN:${line},${name}`), ...rows.map(({ name, hits }) => `FNDA:${hits},${name}`),
    ...code.split("\n").map((_, index) => `DA:${index + 1},1`), "end_of_record", "",
  ].join("\n");
  const { lines } = checkScripts(t, { "scripts/a.js": code }, { report });
  return Object.fromEntries(lines.map((line) => / (\d+)%  (\S+) \(/.exec(line)).filter(Boolean).map(([, percent, name]) => [name, Number(percent)]));
}

test("a function that no test calls is not covered, also when Node says that its lines ran", (t) => {
  const code = "const block = (a) => {\n  return a;\n};\nconst twoLines = (a) =>\n  (a);\nconst oneLine = (a) => a;\nconst called = (a) =>\n  (a);\n";
  assert.deepEqual(coverageOf(t, code, { 1: [["block", 0]], 4: [["twoLines", 0]], 6: [["oneLine", 0]], 7: [["called", 2]] }), {
    block: 0, twoLines: 0, oneLine: 0, called: 100,
  });
});

test("of several functions in one line, only those that no test calls are not covered", (t) => {
  // Node names a constructor after its class, and writes one row more for the static fields, which always run.
  const code = "class Q { constructor() {} go() {} get size() { return 1; } static #x = () => 1; }\nconst api = { a() {}, b: () => 1 };\n";
  const calls = (constructor, go, size) => ({
    1: [["Q", constructor], ["go", go], ["get size", size], ["<static_initializer>", 1], ["#x", 0]], 2: [["a", 0], ["b", 3]],
  });
  assert.deepEqual(coverageOf(t, code, calls(1, 0, 1)), { constructor: 100, go: 0, size: 100, "#x": 0, a: 0, b: 100 });
  // Nothing says which of the two has no calls.
  assert.deepEqual(coverageOf(t, code, calls(0, 1, 1)), { constructor: 0, go: 100, size: 0, "#x": 0, a: 0, b: 100 });
});

test("functions with the same name in one line are covered only when the tests call all of them", (t) => {
  const code = "const api = { a: { run() {} }, b: { run() {} } };\n";
  assert.deepEqual(coverageOf(t, code, { 1: [["run", 1], ["run", 0]] }), { run: 0 });
  assert.deepEqual(coverageOf(t, code, { 1: [["run", 1], ["run", 1]] }), { run: 100 });
});

test("a function inside a function that no test calls is not covered, although Node does not list it", (t) => {
  const code = "const outer = () => {\n  return () => 1; }; const next = () => 1;\nconst short = () => () => 1;\n";
  assert.deepEqual(coverageOf(t, code, { 1: [["outer", 0]], 2: [["next", 1]], 3: [["short", 0]] }), {
    outer: 0, "(anonymous)": 0, next: 100, short: 0,
  });
});
