// Prints the metrics of the last `npm run check:crap` and `npm run test:branches` as one line of JSON, for the dashboard.
const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const { LIMIT, scoreMod } = require("./check-crap.js");

const DATA = path.join(__dirname, "../../.factorio-test");

// Adds `branches` and `taken` to each function. A branch belongs to the innermost function around it.
function countBranches(functions, report) {
  const result = functions.map((fn) => ({ ...fn, branches: 0, taken: 0 }));
  let file;
  for (const row of report.split("\n")) {
    if (row.startsWith("SF:")) file = row.slice(3);
    if (!row.startsWith("BRDA:")) continue;
    const [line, , , taken] = row.slice(5).split(",").map(Number);
    const [inner] = result
      .filter((fn) => fn.file === file && fn.start <= line && line <= fn.end)
      .sort((a, b) => a.end - a.start - (b.end - b.start));
    if (!inner) continue;
    inner.branches += 1;
    if (taken > 0) inner.taken += 1;
  }
  return result;
}

function summarize(functions, tests) {
  const sum = (key) => functions.reduce((total, fn) => total + fn[key], 0);
  const percent = (part, whole) => Math.round((sum(part) / sum(whole)) * 1000) / 10;
  return {
    tests: tests.passed,
    lineCoverage: percent("hit", "lines"),
    branchCoverage: percent("taken", "branches"),
    functions: functions.length,
    limit: LIMIT,
    aboveLimit: functions.filter((fn) => fn.crap > LIMIT).length,
    details: functions.map(({ name, file, start, complexity, crap, lines, hit, branches, taken }) => ({
      name, file: file.replace("squirrel_madness/scripts/", ""), line: start, complexity, crap, lines, hit, branches, taken,
    })),
  };
}

// Returns the number of commits per file in the 90 days before the commit. Needs the full git history.
function countCommits(date) {
  const since = new Date(Date.parse(date) - 90 * 24 * 60 * 60 * 1000).toISOString();
  const files = execFileSync(
    "git",
    ["log", `--since=${since}`, "--no-merges", "--format=", "--name-only", "--", ":(top)squirrel_madness/scripts"],
    { encoding: "utf8" }
  );
  const commits = {};
  for (const file of files.split("\n").filter(Boolean)) {
    const name = file.replace("squirrel_madness/scripts/", "");
    commits[name] = (commits[name] ?? 0) + 1;
  }
  return commits;
}

module.exports = { countBranches, summarize };

if (require.main === module) {
  // In UTC, so that the dates of all commits can be compared as text.
  const [sha, date] = execFileSync("git", ["show", "-s", "--date=format-local:%Y-%m-%dT%H:%M:%SZ", "--format=%H %cd"], {
    encoding: "utf8",
    env: { ...process.env, TZ: "UTC" },
  }).trim().split(" ");
  const { summary } = JSON.parse(fs.readFileSync(path.join(DATA, "test-results.json"), "utf8"));
  const output = path.join(DATA, "script-output");
  const report = fs.readFileSync(path.join(output, "branches.info"), "utf8");
  const functions = countBranches(scoreMod(path.join(output, "lcov.info")), report);
  console.log(JSON.stringify({ sha, date, ...summarize(functions, summary), commits: countCommits(date) }));
}
