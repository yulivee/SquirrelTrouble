// Runs all runtime tests and writes line coverage to ../.factorio-test/script-output/lcov.info.
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");

const LCOV = path.join(__dirname, "../../.factorio-test/script-output/lcov.info");

fs.rmSync(LCOV, { force: true });
const { status } = spawnSync(
  process.execPath,
  [
    path.join(__dirname, "test-factorio.js"),
    "run",
    // These arguments replace the ones in factorio-test.json, so repeat that one here.
    "--factorio-args=--check-unused-prototype-data",
    "--factorio-args=--enable-unsafe-lua-debug-api",
  ],
  { stdio: "inherit" }
);
if (status !== 0) process.exit(status ?? 1);
if (!fs.existsSync(LCOV)) {
  console.error(`Error: the test run wrote no coverage to ${LCOV}`);
  process.exit(1);
}
