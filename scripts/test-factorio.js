// Runs FactorioTest on every system: `node scripts/test-factorio.js run [options] [filter...]`.
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const { parseEnv } = require("node:util");

const ROOT = path.join(__dirname, "..");
const LOG = path.join(ROOT, "../.factorio-test/factorio-current.log");

function command(args) {
  if (process.platform !== "win32") {
    return ["bash", ["scripts/test-factorio.sh", ...args]];
  }
  // On Windows, `bash` can be the one of WSL, which cannot use this Node installation.
  const envFile = path.join(ROOT, ".env.local");
  // The file wins over a system variable, as in test-factorio.sh. process.loadEnvFile does the opposite.
  if (fs.existsSync(envFile)) Object.assign(process.env, parseEnv(fs.readFileSync(envFile, "utf8")));
  // Without a path, factorio-test-cli searches for Factorio.
  const factorio = process.env.FACTORIO_PATH ? ["--factorio-path", process.env.FACTORIO_PATH] : [];
  // The path comes first, because an option such as --factorio-args takes all values after it.
  return [process.execPath, ["node_modules/factorio-test-cli/cli.js", args[0], ...factorio, ...args.slice(1)]];
}

// Factorio ignores prototype fields that it does not know, for example misspelled
// ones. factorio-test.json makes it list them in its log; any entry fails the run.
function checkUnusedPrototypeFields() {
  const log = fs.readFileSync(LOG, "utf8");
  if (!log.includes("Finished checking unused prototype data")) {
    console.error(`Error: no check for unused prototype fields in ${LOG}`);
    return 1;
  }
  const unused = log.match(/Value ROOT.* was not used\./g);
  if (unused) {
    console.log(unused.join("\n"));
    console.error("Error: Factorio does not use the prototype fields above");
    return 1;
  }
  return 0;
}

const { status, error } = spawnSync(...command(process.argv.slice(2)), { cwd: ROOT, stdio: "inherit" });
if (error) throw error;
process.exitCode = status === 0 ? checkUnusedPrototypeFields() : (status ?? 1);
