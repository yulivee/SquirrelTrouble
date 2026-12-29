// Runs our own rules and luacheck: `lint-lua.js`. Both run, also when the first one fails, so one run shows all findings.
const { spawnSync } = require("node:child_process");
const path = require("node:path");

const checks = [
  [process.execPath, ["scripts/check-lua-rules.js"]],
  ["bash", ["scripts/check-lua.sh", "lint"]],
];

// Returns the exit code.
function main(spawn = spawnSync) {
  let exitCode = 0;
  for (const [command, args] of checks) {
    const { status, error } = spawn(command, args, { cwd: path.join(__dirname, ".."), stdio: "inherit" });
    if (error) console.error(`Error: cannot run ${command}: ${error.message}`);
    if (status !== 0) exitCode = 1;
  }
  return exitCode;
}

module.exports = { main };

if (require.main === module) process.exitCode = main();
