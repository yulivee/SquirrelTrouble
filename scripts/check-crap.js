// Fails when a Lua function is both complex and badly tested: `npm run check:crap`.
//
// CRAP = complexity² × (1 − coverage)³ + complexity
//
// `check-crap.js <lcov file>` compares the scores with tools/crap-baseline.json.
// `--update-baseline` writes the current scores above the limit into that file.
const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");

const LIZARD = "lizard==1.26.2";
const LIMIT = 30;
const ROOT = path.join(__dirname, "..");
const BASELINE = path.join(ROOT, "tools", "crap-baseline.json");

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

function parseLizardCsv(text) {
  const functions = [];
  for (const row of text.split("\n")) {
    const match = row.match(/^\d+,(\d+),\d+,\d+,\d+,"[^"]*","([^"]*)","([^"]*)","[^"]*",(\d+),(\d+)/);
    if (match) {
      const [, complexity, file, name, start, end] = match;
      functions.push({ file, name, complexity: +complexity, start: +start, end: +end });
    } else if (row.trim() !== "") {
      throw new Error(`Unknown lizard output: ${row}`);
    }
  }
  return functions;
}

function scoreFunctions(functions, coverage) {
  return functions.map((fn) => {
    const inner = functions.filter(
      (other) => other !== fn && other.file === fn.file && other.start >= fn.start && other.end <= fn.end
    );
    let total = 0;
    let hit = 0;
    for (const [line, hits] of coverage[fn.file] ?? []) {
      // The first line of a function runs in the code around it.
      const own = (line > fn.start || fn.start === fn.end) && line <= fn.end;
      if (!own || inner.some((other) => line > other.start && line <= other.end)) continue;
      total += 1;
      if (hits > 0) hit += 1;
    }
    // Coverage has no lines for a function that no test calls.
    const covered = total === 0 ? 0 : hit / total;
    const crap = fn.complexity ** 2 * (1 - covered) ** 3 + fn.complexity;
    return { ...fn, key: `${fn.file}:${fn.name}`, coverage: covered, crap: Math.round(crap * 10) / 10 };
  });
}

function findRegressions(functions, baseline) {
  return functions.filter((fn) => fn.crap > LIMIT && !(fn.crap <= baseline[fn.key]));
}

function main(args) {
  const update = args.includes("--update-baseline");
  const lcovPath = args.find((arg) => !arg.startsWith("--"));
  const coverage = parseLcov(fs.readFileSync(lcovPath, "utf8"));
  if (Object.keys(coverage).length === 0) throw new Error(`No coverage data in ${lcovPath}`);

  const csv = execFileSync(
    "pipx",
    ["run", "--spec", LIZARD, "lizard", "-l", "lua", "--csv", "-x", "*/scripts/tests.lua", "squirrel_madness/scripts"],
    { cwd: ROOT, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] }
  );
  const functions = scoreFunctions(parseLizardCsv(csv), coverage).sort((a, b) => b.crap - a.crap);
  if (functions.length === 0) throw new Error("lizard found no functions");

  console.log("  CRAP   CC   Cov  Function");
  for (const fn of functions.slice(0, 15)) {
    const percent = `${Math.round(fn.coverage * 100)}%`;
    console.log(
      `${fn.crap.toFixed(1).padStart(6)} ${String(fn.complexity).padStart(4)} ${percent.padStart(5)}  ${fn.name} (${fn.file}:${fn.start})`
    );
  }

  if (update) {
    const above = functions.filter((fn) => fn.crap > LIMIT).reverse();
    // Functions can share a key. The last one, with the highest score, wins.
    const entries = Object.fromEntries(above.map((fn) => [fn.key, fn.crap]));
    fs.writeFileSync(BASELINE, JSON.stringify(entries, Object.keys(entries).sort(), 2) + "\n");
    console.log(`Wrote ${Object.keys(entries).length} function(s) to ${path.relative(ROOT, BASELINE)}`);
    return;
  }

  const regressions = findRegressions(functions, JSON.parse(fs.readFileSync(BASELINE, "utf8")));
  for (const fn of regressions) {
    const message = `CRAP score of ${fn.name} is ${fn.crap}, limit ${LIMIT}. Add tests or make the function simpler.`;
    console.log(
      process.env.GITHUB_ACTIONS
        ? `::error file=${fn.file},line=${fn.start}::${message}`
        : `${fn.file}:${fn.start}: ${message}`
    );
  }
  console.log(`CRAP check: ${functions.length} functions, ${regressions.length} new or worse above ${LIMIT}`);
  if (regressions.length > 0) process.exitCode = 1;
}

module.exports = { parseLcov, parseLizardCsv, scoreFunctions, findRegressions };

if (require.main === module) main(process.argv.slice(2));
