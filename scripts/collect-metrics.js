// Prints the metrics of the last `npm run check:crap` as one line of JSON, for the dashboard.
const { execFileSync } = require("node:child_process");
const path = require("node:path");
const { LIMIT, scoreMod } = require("./check-crap.js");

const DATA = path.join(__dirname, "../../.factorio-test");

function summarize(functions, tests) {
  const sum = (key) => functions.reduce((total, fn) => total + fn[key], 0);
  return {
    tests: tests.passed,
    coverage: Math.round((sum("hit") / sum("lines")) * 1000) / 10,
    functions: functions.length,
    limit: LIMIT,
    aboveLimit: functions.filter((fn) => fn.crap > LIMIT).length,
    worst: functions.slice(0, 15).map(({ name, file, start, complexity, coverage, crap }) => ({
      name, file, line: start, complexity, coverage: Math.round(coverage * 100), crap,
    })),
  };
}

module.exports = { summarize };

if (require.main === module) {
  const [sha, date] = execFileSync("git", ["show", "-s", "--format=%H %cI"], { encoding: "utf8" }).trim().split(" ");
  const { summary } = require(path.join(DATA, "test-results.json"));
  const functions = scoreMod(path.join(DATA, "script-output/lcov.info"));
  console.log(JSON.stringify({ sha, date, ...summarize(functions, summary) }));
}
