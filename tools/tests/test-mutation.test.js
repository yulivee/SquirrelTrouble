const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { summarize } = require("../../scripts/mutation-results.js");
const { currentCommit, listNodeScripts, main, measureNodeScripts, strykerPlugins, toLuaReport } = require("../../scripts/test-mutation.js");

const FILE = "scripts/a.js";
const CODE = "const add = (a, b) => {\r\n  return a + b;\r\n};\r\nif (require.main === module) add(1, 2);\r\n";

// Lines and columns start with 1 in the report of Stryker, and the end is the column after the last character.
function mutant(status, [line, column], [endLine, endColumn], replacement, extra) {
  return {
    id: "1", mutatorName: "ArithmeticOperator", replacement, status,
    location: { start: { line, column }, end: { line: endLine, column: endColumn } }, ...extra,
  };
}
const plus = (status, extra) => mutant(status, [2, 10], [2, 15], "a - b", extra);

const run = (...mutants) => summarize(toLuaReport({ source: CODE, mutants }), CODE, FILE, "abc");

test("a survivor of Stryker has the format of a Lua survivor, with columns that start with 0", () => {
  assert.deepEqual(run(plus("Survived")).survivors, [
    { line: 2, column: 9, code: "return a + b;", operator: "ArithmeticOperator", original: "a + b", replacement: "a - b" },
  ]);
});

test("a survivor over several lines keeps its whole code", () => {
  const [survivor] = run(mutant("Survived", [1, 23], [3, 2], "{\r\n}")).survivors;
  assert.equal(survivor.original, "{\n  return a + b;\n}");
  assert.equal(survivor.replacement, "{\n}");
});

test("a change that no test reaches counts as not noticed", () => {
  const { score, noticed, mutants, survivors, mutantLines } = run(plus("Killed"), plus("NoCoverage"), plus("Survived"));
  assert.deepEqual([score, noticed, mutants, survivors.length, mutantLines], [33.3, 1, 3, 2, [2, 2, 2]]);
});

test("a change that makes the test file crash counts as noticed", () => {
  assert.equal(run(plus("RuntimeError")).score, 100);
});

test("a change that makes the tests hang counts as noticed by a timeout", () => {
  const { score, timedOut } = run(plus("Timeout"));
  assert.deepEqual([score, timedOut], [100, 1]);
});

const condition = (object, property) => ({
  node: {
    type: "BinaryExpression",
    left: { type: "MemberExpression", object: { type: "Identifier", name: object }, property: { type: "Identifier", name: property } },
  },
});

test("the condition of the start block does not count, because a change would run the script inside of the tests", () => {
  const [{ value: ignorer }] = strykerPlugins;
  const statusReason = ignorer.shouldIgnore(condition("require", "main"));
  assert.ok(statusReason);
  assert.equal(run(plus("Killed"), plus("Ignored", { statusReason })).mutants, 1);
});

test("every other condition counts", () => {
  const [{ value: ignorer }] = strykerPlugins;
  const others = [condition("require", "cache"), condition("process", "main"), { node: { type: "Identifier", name: "a" } },
    { node: { type: "BinaryExpression", left: { type: "Identifier", name: "a" } } }];
  assert.deepEqual(others.map((path) => ignorer.shouldIgnore(path)), [undefined, undefined, undefined, undefined]);
});

test("a change that a comment in the script hides is an error", () => {
  assert.throws(() => run(plus("Ignored", { statusReason: "Ignored using a comment" })), /line 2: no result/);
});

// Stands in for Stryker: it finds its settings in the file from the command line, and writes its report where they say.
function setUp(t, mutants, status = 0) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "mutation-node-"));
  t.after(() => fs.rmSync(root, { recursive: true }));
  const runs = [];
  const spawn = (command, args, options) => {
    const config = JSON.parse(fs.readFileSync(args.at(-1), "utf8"));
    runs.push({ command, args, options, config });
    const files = Object.fromEntries(config.mutate.map((file) => [file, { source: CODE, mutants }]));
    if (status === 0) fs.writeFileSync(config.jsonReporter.fileName, JSON.stringify({ files }));
    return { status };
  };
  const read = (name) => JSON.parse(fs.readFileSync(path.join(root, "mutation-reports-node", name), "utf8"));
  return { root, runs, read, measure: (files) => measureNodeScripts(files, { root, spawn, commit: "abc", workers: 2 }) };
}

test("each measured script gets its own results, stored and returned", (t) => {
  const { measure, read } = setUp(t, [plus("Killed"), plus("NoCoverage")]);
  const results = measure(["scripts/a.js", "scripts/b.js"]);

  assert.deepEqual(results.map(({ file, commit, score }) => [file, commit, score]), [["scripts/a.js", "abc", 50], ["scripts/b.js", "abc", 50]]);
  assert.deepEqual([read("a.json"), read("b.json")], results);
});

test("a survivor over several lines is stored with its first and last line only", (t) => {
  const { measure } = setUp(t, [mutant("Survived", [1, 23], [3, 2], "{ \n  a;\n  b;\n  }"), plus("Survived")]);
  const [{ survivors: [long, short] }] = measure(["scripts/a.js"]);
  assert.deepEqual([long.original, long.replacement], ["{ … }", "{ … }"]);
  assert.deepEqual([short.original, short.replacement], ["a + b", "a - b"]);
});

test("Stryker changes only the given scripts, and runs the tests that need no Factorio", (t) => {
  const { root, measure, runs } = setUp(t, [plus("Killed")]);
  measure(["scripts/a.js"]);
  const [{ command, args, options, config }] = runs;

  assert.equal(command, process.execPath);
  assert.match(args[0], /stryker\.js$/);
  assert.equal(args[1], "run");
  assert.deepEqual(options, { cwd: root, stdio: "inherit" });
  assert.deepEqual([config.mutate, config.concurrency, config.testRunner], [["scripts/a.js"], 2, "tap"]);
  assert.deepEqual(config.tap, { testFiles: ["tools/tests/!(asset-paths).test.js"], nodeArgs: ["--test-reporter=tap"] });
  assert.equal(path.basename(config.htmlReporter.fileName), "a.html");
  assert.equal(fs.existsSync(args[2]), false, "the settings and the report of Stryker are deleted");
});

test("Stryker copies only the files that the tests read", (t) => {
  const { measure, runs } = setUp(t, [plus("Killed")]);
  measure(["scripts/a.js"]);
  assert.deepEqual(runs[0].config.ignorePatterns, [
    "**", "!factorio-test.json", "!factorio-test.json/**", "!scripts", "!scripts/**",
    "!squirrel_madness", "!squirrel_madness/**", "!tools", "!tools/**",
  ]);
});

test("Stryker loads the plugin that protects the start block, and writes both reports", (t) => {
  const { measure, runs } = setUp(t, [plus("Killed")]);
  measure(["scripts/a.js"]);
  const [{ config }] = runs;
  assert.deepEqual(config.plugins, ["@stryker-mutator/tap-runner", require.resolve("../../scripts/test-mutation.js")]);
  assert.equal(strykerPlugins[0].kind, "Ignore");
  assert.ok(strykerPlugins[0].name);
  assert.deepEqual(config.ignorers, [strykerPlugins[0].name]);
  assert.deepEqual(config.reporters, ["json", "html"]);
});

test("several scripts share one web page", (t) => {
  const { measure, runs } = setUp(t, [plus("Killed")]);
  measure(["scripts/a.js", "scripts/b.js"]);
  assert.equal(path.basename(runs[0].config.htmlReporter.fileName), "index.html");
});

test("a run of Stryker that fails is an error and stores no results", (t) => {
  const { root, measure } = setUp(t, [], 1);
  assert.throws(() => measure(["scripts/a.js"]), /Stryker failed/);
  assert.deepEqual(fs.readdirSync(root), []);
});

test("a commit is marked when a file that the tests can read has uncommitted changes", () => {
  const git = (changed) => (command, ...args) => {
    if (command === "rev-parse") return "abc\n";
    assert.equal(command, "status");
    return args.slice(args.indexOf("--") + 1).includes(changed) ? ` M ${changed}\n` : "";
  };
  assert.equal(currentCommit(git("docs")), "abc");
  for (const input of ["scripts", "tools", "squirrel_madness", "factorio-test.json", "package-lock.json"]) {
    assert.equal(currentCommit(git(input)), "abc-dirty", input);
  }
});

test("all Node scripts are found", () => {
  const scripts = listNodeScripts();
  assert.ok(scripts.includes("scripts/test-mutation.js"));
  assert.deepEqual(scripts.filter((file) => !/^scripts\/[\w-]+\.js$/.test(file)), []);
});

// Returns the exit code, the output, and what the command started.
function command(...args) {
  const started = [], output = [];
  const status = main(args, {
    scripts: ["scripts/a.js", "scripts/b.js"],
    measure: (files) => {
      started.push(files);
      return files.map((file) => ({ file, score: 50, mutants: 2, noticed: 1, timedOut: 0 }));
    },
    spawn: (program, programArgs) => {
      started.push([program, ...programArgs]);
      return { status: 3 };
    },
    out: { log: (line) => output.push(line), error: (line) => output.push(line) },
  });
  return { status, started, output: output.join("\n") };
}

test("one Node script can be measured, also with a path as Windows completes it", () => {
  for (const name of ["scripts/a.js", "./scripts/a.js", ".\\scripts\\a.js"]) {
    const { status, started, output } = command(name);
    assert.deepEqual([status, started], [0, [["scripts/a.js"]]]);
    assert.equal(output, "Mutation score: 50 % (1 of 2 changes noticed, 0 by a timeout)\nResults: mutation-reports-node/a.json, mutation-reports-node/a.html");
  }
});

test("the folder stands for all Node scripts, and the output names each of them", () => {
  for (const name of ["scripts", "scripts/"]) {
    const { status, started, output } = command(name);
    assert.deepEqual([status, started], [0, [["scripts/a.js", "scripts/b.js"]]]);
    assert.match(output, /^Mutation score: 50 % .*\nResults: mutation-reports-node\/a\.json, mutation-reports-node\/index\.html\nMutation score: .*\nResults: .*b\.json/);
  }
});

test("a Lua script goes to the script for Linux, which decides the exit code", () => {
  const file = "squirrel_madness/scripts/a.lua";
  assert.deepEqual(command(file), { status: 3, started: [["bash", "scripts/test-mutation.sh", file]], output: "" });
});

test("a system without bash gets an error for a Lua script", () => {
  const output = [];
  const spawn = () => ({ status: null, error: new Error("spawn bash ENOENT") });
  assert.equal(main(["a.lua"], { spawn, out: { log: (line) => output.push(line), error: (line) => output.push(line) } }), 1);
  assert.match(output.join(), /cannot run bash: spawn bash ENOENT/);
});

test("other arguments print the usage and start nothing", () => {
  for (const args of [[], ["scripts/missing.js"], ["scripts/a.js", "scripts/b.js"], ["a.lua", "b.lua"]]) {
    const { status, started, output } = command(...args);
    assert.deepEqual([status, started], [1, []]);
    assert.match(output, /^Usage: /);
  }
});
