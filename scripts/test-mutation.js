// Mutation test: changes a script in many small ways and checks that the tests notice.
//
//   test-mutation.js squirrel_madness/scripts/regions/math.lua    a Lua script, needs Linux: see test-mutation.sh
//   test-mutation.js scripts/check-crap.js                        a Node script, works on every system without Factorio
//   test-mutation.js scripts                                      all Node scripts
//
// For Node scripts, Stryker makes the changes. The results go to mutation-reports-node/ in the same format as for Lua.
// The folder is not the one for Lua, because the dashboard shows only Lua scripts.
const { execFileSync, spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { scoreLine, summarize } = require("./mutation-results.js");

const ROOT = path.join(__dirname, "..");
const STRYKER = path.join(ROOT, "node_modules/@stryker-mutator/core/bin/stryker.js");
const RESULTS = "mutation-reports-node";
// Everything that the Node tests read. Stryker runs them in a copy of these files.
const INPUTS = ["factorio-test.json", "scripts", "squirrel_madness", "tools"];
const USAGE = `Usage: test-mutation.js <script>
  squirrel_madness/scripts/<path of the Lua file>
  scripts/<name>.js
  scripts  (all Node scripts)`;

// A change that crashes a test file while it loads is a RuntimeError, so the tests noticed it.
const CATEGORIES = { Killed: "killed", RuntimeError: "killed", Timeout: "timed_out", Survived: "survived", NoCoverage: "survived" };

// With a changed `require.main === module`, a test that loads a script would also start it, and with it Factorio or Stryker.
const START_CONDITION = "The condition of the start block";
const strykerPlugins = [{
  kind: "Ignore",
  name: "start-condition",
  value: {
    shouldIgnore: ({ node: { left } }) =>
      left?.object?.name === "require" && left.property.name === "main" ? START_CONDITION : undefined,
  },
}];

function strykerConfig(files, report, webPage, workers) {
  return {
    mutate: files,
    concurrency: workers,
    testRunner: "tap",
    plugins: ["@stryker-mutator/tap-runner", __filename],
    ignorers: strykerPlugins.map(({ name }) => name),
    tap: {
      // The test of the asset paths needs an installed Factorio, and tests no script.
      testFiles: ["tools/tests/!(asset-paths).test.js"],
      // Newer versions of Node print another format by default.
      nodeArgs: ["--test-reporter=tap"],
    },
    ignorePatterns: ["**", ...INPUTS.flatMap((input) => [`!${input}`, `!${input}/**`])],
    cleanTempDir: "always",
    reporters: ["json", "html"],
    jsonReporter: { fileName: report },
    htmlReporter: { fileName: webPage },
  };
}

const unixLines = (code) => code.replaceAll("\r\n", "\n");

// Returns the code between two positions of a Stryker report, where lines and columns start with 1.
function cut(code, { start, end }) {
  const rows = code.split("\n").slice(start.line - 1, end.line);
  rows.push(rows.pop().slice(0, end.column - 1));
  rows[0] = rows[0].slice(start.column - 1);
  return rows.join("\n");
}

// Turns the part of a Stryker report about one script into the report format of lua-mutation-test.
function toLuaReport({ source, mutants }) {
  const code = unixLines(source);
  return {
    results: mutants.filter(({ statusReason }) => statusReason !== START_CONDITION).map(({ id, mutatorName, replacement, status, location }) => ({
      id,
      line: location.start.line,
      column: location.start.column - 1,
      operator: mutatorName,
      original: cut(code, location),
      replacement: unixLines(replacement),
      category: CATEGORIES[status] ?? status,
    })),
  };
}

// A removed function body can be long, and its position is enough to find it.
function shorten(code) {
  const rows = code.split("\n");
  return rows.length === 1 ? code : `${rows[0].trimEnd()} … ${rows.at(-1).trim()}`;
}

const nameOf = (file) => path.basename(file, ".js");
const webPageOf = (files) => `${RESULTS}/${files.length === 1 ? nameOf(files[0]) : "index"}.html`;

const listNodeScripts = () => fs.readdirSync(__dirname).filter((name) => name.endsWith(".js")).sort().map((name) => `scripts/${name}`);

const runGit = (...args) => execFileSync("git", args, { cwd: ROOT, encoding: "utf8", maxBuffer: 1024 ** 3 });

function currentCommit(git = runGit) {
  const changes = git("status", "--porcelain", "--untracked-files=all", "--", ...INPUTS, "package-lock.json");
  return git("rev-parse", "HEAD").trim() + (changes === "" ? "" : "-dirty");
}

// Measures the given Node scripts together, for example ["scripts/check-crap.js"], and returns the results of each.
// It also stores them in mutation-reports-node/<name>.json.
function measureNodeScripts(files, { root = ROOT, spawn = spawnSync, commit = currentCommit(), workers = Number(process.env.WORKERS ?? 4) } = {}) {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "stryker-"));
  try {
    const report = path.join(folder, "report.json");
    const config = path.join(folder, "config.json");
    fs.writeFileSync(config, JSON.stringify(strykerConfig(files, report, path.join(root, webPageOf(files)), workers)));
    const { status, error } = spawn(process.execPath, [STRYKER, "run", config], { cwd: root, stdio: "inherit" });
    if (status !== 0) throw new Error("Stryker failed, see the output above", { cause: error });

    const measured = JSON.parse(fs.readFileSync(report, "utf8")).files;
    fs.mkdirSync(path.join(root, RESULTS), { recursive: true });
    return files.map((file) => {
      const results = summarize(toLuaReport(measured[file]), measured[file].source, file, commit);
      results.survivors = results.survivors.map((survivor) => ({
        ...survivor, original: shorten(survivor.original), replacement: shorten(survivor.replacement),
      }));
      fs.writeFileSync(path.join(root, RESULTS, `${nameOf(file)}.json`), `${JSON.stringify(results, null, 2)}\n`);
      return results;
    });
  } finally {
    fs.rmSync(folder, { recursive: true });
  }
}

// Returns the path of a script as our lists name it, also from a path as Windows completes it.
const normalize = (file) => path.posix.join(file.replaceAll("\\", "/"), ".");

// Returns the exit code.
function main(args, { scripts = listNodeScripts(), measure = measureNodeScripts, spawn = spawnSync, out = console } = {}) {
  const [target = ""] = args;
  if (args.length === 1 && target.endsWith(".lua")) {
    const { status, error } = spawn("bash", ["scripts/test-mutation.sh", target], { cwd: ROOT, stdio: "inherit" });
    if (error) out.error(`Error: cannot run bash: ${error.message}`);
    return status ?? 1;
  }

  const name = normalize(target);
  const files = scripts.filter((file) => name === "scripts" || file === name);
  if (args.length !== 1 || files.length === 0) {
    out.error(USAGE);
    return 1;
  }
  for (const results of measure(files)) {
    out.log(`${scoreLine(results)}\nResults: ${RESULTS}/${nameOf(results.file)}.json, ${webPageOf(files)}`);
  }
  return 0;
}

module.exports = { currentCommit, listNodeScripts, main, measureNodeScripts, normalize, runGit, strykerPlugins, toLuaReport };

if (require.main === module) process.exitCode = main(process.argv.slice(2));
