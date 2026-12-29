// Runs all runtime tests and writes line coverage to ../.factorio-test/script-output/lcov.info.
const fs = require("node:fs");
const { factorioArgs } = require("../factorio-test.json");
const { LCOV } = require("./check-crap.js");
const { run } = require("./test-factorio.js");

// Returns the exit code.
function main({ runTests = run, report = LCOV } = {}) {
  fs.rmSync(report, { force: true });
  // These arguments replace the ones in factorio-test.json, so pass those along.
  const status = runTests(["run", ...[...factorioArgs, "--enable-unsafe-lua-debug-api"].map((arg) => `--factorio-args=${arg}`)]);
  if (status !== 0) return status;
  if (!fs.existsSync(report)) {
    console.error(`Error: the test run wrote no coverage to ${report}`);
    return 1;
  }
  return 0;
}

module.exports = { main };

if (require.main === module) process.exitCode = main();
