// Fails when a Lua function is both complex and badly tested: `npm run check:crap`.
//
// CRAP = complexity² × (1 − coverage)³ + complexity
//
// `check-crap.js` reads the coverage of the last `npm run test:coverage` and compares the scores with tools/crap-baseline.json.
// `--update-baseline` writes lower scores into that file and removes functions
// that are no longer above the limit. It refuses when a function is new or worse.
const fs = require("node:fs");
const path = require("node:path");
const luaparse = require("luaparse");
const { DATA } = require("./test-factorio.js");

const LIMIT = 15;
const ROOT = path.join(__dirname, "..");
const SCRIPTS = "squirrel_madness/scripts";
const BASELINE = path.join(ROOT, "tools", "crap-baseline.json");
const LCOV = path.join(DATA, "script-output/lcov.info");

const BRANCHES = new Set([
  "IfClause", "ElseifClause", "WhileStatement", "RepeatStatement",
  "ForNumericStatement", "ForGenericStatement", "LogicalExpression",
]);

// Returns {file: Map(line -> hits)}.
function parseLcov(text) {
  const files = {};
  let lines;
  for (const row of text.split("\n")) {
    if (row.startsWith("SF:")) {
      lines = files[row.slice(3)] = new Map();
    } else if (row.startsWith("DA:")) {
      const [line, hits] = row.slice(3).split(",").map(Number);
      lines.set(line, hits);
    }
  }
  return files;
}

// "M.run" for `M.run`, and undefined for anything without a plain name.
function nameOf(node) {
  if (node?.type === "Identifier") return node.name;
  if (node?.type === "MemberExpression") return `${nameOf(node.base)}${node.indexer}${node.identifier.name}`;
}

// Returns the functions in the code with their cyclomatic complexity.
function measureFunctions(file, code) {
  const functions = [];

  function visit(node, current, name) {
    if (Array.isArray(node)) {
      for (const child of node) visit(child, current);
      return;
    }
    if (!node?.type) return;

    if (node.type === "FunctionDeclaration") {
      const { start, end } = node.loc;
      current = { file, name: nameOf(node.identifier) ?? name ?? "(anonymous)", complexity: 1, start: start.line, end: end.line };
      functions.push(current);
    } else if (BRANCHES.has(node.type) && current) {
      current.complexity += 1;
    }

    if (node.type === "AssignmentStatement" || node.type === "LocalStatement") {
      node.init.forEach((value, index) => visit(value, current, nameOf(node.variables[index])));
      visit(node.variables, current);
    } else if (node.type === "TableKeyString") {
      visit(node.value, current, node.key.name);
    } else {
      for (const child of Object.values(node)) if (typeof child === "object") visit(child, current);
    }
  }

  visit(luaparse.parse(code, { luaVersion: "5.2", locations: true, comments: false }), undefined);
  return functions;
}

function scoreFunctions(functions, coverage) {
  return functions.map((fn) => {
    const inner = functions.filter(
      (other) => other !== fn && other.file === fn.file && other.start >= fn.start && other.end <= fn.end
    );
    // The first line of a function runs in the code around it.
    const firstOwn = fn.start === fn.end ? fn.start : fn.start + 1;
    const isOwn = (line) =>
      line >= firstOwn && line <= fn.end &&
      !inner.some((other) => line > other.start && line <= other.end);
    let lines = 0;
    let hit = 0;
    for (const [line, hits] of coverage[fn.file] ?? []) {
      if (!isOwn(line)) continue;
      // Lua never runs the line of the last `end` when the function returns before it.
      if (hits === 0 && line === fn.end && fn.start !== fn.end) continue;
      lines += 1;
      if (hits > 0) hit += 1;
    }
    // Coverage has no lines for a function that no test calls, so count its lines in the source.
    if (lines === 0) for (let line = fn.start; line <= fn.end; line += 1) if (isOwn(line) && (line < fn.end || fn.start === fn.end)) lines += 1;
    const covered = lines === 0 ? 0 : hit / lines;
    const crap = fn.complexity ** 2 * (1 - covered) ** 3 + fn.complexity;
    return { ...fn, key: `${fn.file}:${fn.name}`, lines, hit, coverage: covered, crap: Math.round(crap * 10) / 10 };
  });
}

// Returns the functions that are new or worse above the limit. Without any, `lowered` is the baseline of today's scores.
function compareWithBaseline(functions, baseline) {
  const above = functions.filter((fn) => fn.crap > LIMIT);
  const regressions = above.filter((fn) => !(fn.crap <= baseline[fn.key]));
  if (regressions.length > 0) return { regressions };

  // Functions can share a key, and the highest score counts.
  const lowered = {};
  for (const fn of above.sort((a, b) => a.key < b.key ? -1 : a.key > b.key ? 1 : a.crap - b.crap)) lowered[fn.key] = fn.crap;
  return { regressions, lowered };
}

// Returns the scores of all functions of the mod, the highest first.
function scoreMod(root = ROOT, lcov = LCOV) {
  const coverage = parseLcov(fs.readFileSync(lcov, "utf8"));
  if (Object.keys(coverage).length === 0) throw new Error(`No coverage data in ${lcov}`);

  const files = fs
    .readdirSync(path.join(root, SCRIPTS), { recursive: true })
    .map((name) => name.replaceAll("\\", "/"))
    .filter((name) => name.endsWith(".lua") && name !== "tests.lua")
    .map((name) => `${SCRIPTS}/${name}`);
  const measured = files.flatMap((file) => measureFunctions(file, fs.readFileSync(path.join(root, file), "utf8")));
  const functions = scoreFunctions(measured, coverage).sort((a, b) => b.crap - a.crap);
  if (functions.length === 0) throw new Error("Found no functions");
  return functions;
}

// Compares the scores with the baseline, and returns whether the check passed and the lines to print.
// `update` lowers the baseline. The Node scripts have none, so their `baselineFile` is null.
function check(functions, { update, onGitHub, baselineFile = BASELINE }) {
  const lines = ["  CRAP   CC   Cov  Function"];
  for (const fn of functions.slice(0, 15)) {
    const percent = `${Math.round(fn.coverage * 100)}%`;
    lines.push(
      `${fn.crap.toFixed(1).padStart(6)} ${String(fn.complexity).padStart(4)} ${percent.padStart(5)}  ${fn.name} (${fn.file}:${fn.start})`
    );
  }

  const { regressions, lowered } = compareWithBaseline(functions, baselineFile ? JSON.parse(fs.readFileSync(baselineFile, "utf8")) : {});
  for (const fn of regressions) {
    const message = `CRAP score of ${fn.name} is ${fn.crap}, limit ${LIMIT}. Add tests or make the function simpler.`;
    lines.push(onGitHub ? `::error file=${fn.file},line=${fn.start}::${message}` : `${fn.file}:${fn.start}: ${message}`);
  }
  lines.push(`CRAP check: ${functions.length} functions, ${regressions.length} new or worse above ${LIMIT}`);
  if (regressions.length > 0) {
    if (baselineFile) lines.push("Moved or renamed an old function? Change its entry in tools/crap-baseline.json and keep the score.");
    if (update) lines.push("The baseline was not changed.");
    return { passed: false, lines };
  }

  if (update) {
    fs.writeFileSync(baselineFile, JSON.stringify(lowered, null, 2) + "\n");
    lines.push(`Wrote ${Object.keys(lowered).length} function(s) to ${path.relative(ROOT, baselineFile)}`);
  }
  return { passed: true, lines };
}

// Returns the exit code.
function main(args, { root, lcov, baselineFile, onGitHub = process.env.GITHUB_ACTIONS, out = console } = {}) {
  const { passed, lines } = check(scoreMod(root, lcov), { update: args.includes("--update-baseline"), onGitHub, baselineFile });
  out.log(lines.join("\n"));
  return passed ? 0 : 1;
}

module.exports = { LCOV, LIMIT, parseLcov, measureFunctions, scoreFunctions, compareWithBaseline, scoreMod, check, main };

if (require.main === module) process.exitCode = main(process.argv.slice(2));
