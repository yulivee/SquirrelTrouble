// Runs FactorioTest on every system: `node scripts/test-factorio.js run [options] [filter...]`.
// Other scripts start a run through run(), and find its files in DATA.
const { execFileSync, spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { parseEnv } = require("node:util");
const { findLateRequires, printFindings, readMod } = require("./check-lua-rules.js");

const ROOT = path.join(__dirname, "..");
const DATA = path.join(ROOT, require("../factorio-test.json").dataDirectory);
const CLI = "node_modules/factorio-test-cli/cli.js";

// The system variables and .env.local. The file wins, so that a checkout can use its own Factorio.
function readEnv(file = path.join(ROOT, ".env.local")) {
  return { ...process.env, ...(fs.existsSync(file) ? parseEnv(fs.readFileSync(file, "utf8")) : {}) };
}

// Returns the command line that starts FactorioTest. `toWindowsPath` exists only in WSL.
function commandFor(args, factorio, toWindowsPath) {
  // The Factorio of Windows needs Windows paths everywhere, so it gets the Node of Windows too.
  const leavesWsl = Boolean(toWindowsPath && factorio?.endsWith(".exe"));
  // Without a path, factorio-test-cli searches for Factorio.
  const factorioPath = factorio ? ["--factorio-path", leavesWsl ? toWindowsPath(factorio) : factorio] : [];
  // The path comes first, because an option such as --factorio-args takes all values after it.
  // Not through npx: after `npm ci` on Windows, its launchers start the Node of Windows in WSL.
  return [leavesWsl ? "node.exe" : process.execPath, [CLI, args[0], ...factorioPath, ...args.slice(1)]];
}

const isWsl = ({ platform, release }) => platform === "linux" && /microsoft/i.test(release);
const toWindowsPath = (file) => execFileSync("wslpath", ["-w", file], { encoding: "utf8" }).trim();

// FACTORIO_PLAYER_DATA names a player-data.json with a Factorio login. factorio-test-cli finds it only in this folder.
function linkPlayerData(source, home = os.homedir(), symlink = fs.symlinkSync) {
  if (!fs.existsSync(source)) throw new Error(`FACTORIO_PLAYER_DATA does not exist: ${source}`);
  const link = path.join(home, ".factorio/player-data.json");
  fs.mkdirSync(path.dirname(link), { recursive: true });
  fs.rmSync(link, { force: true });
  symlink(source, link);
}

// Factorio ignores prototype fields that it does not know, for example misspelled
// ones. factorio-test.json makes it list them in its log; any entry fails the run.
function checkUnusedPrototypeFields(logFile) {
  const log = fs.readFileSync(logFile, "utf8");
  if (!log.includes("Finished checking unused prototype data")) {
    console.error(`Error: no check for unused prototype fields in ${logFile}`);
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

// FactorioTest calls a run in which no test ran a success, for example with a typing mistake in the filter.
// Without an output file, or after the watch mode, there are no new results to check.
function checkSomeTestPassed(results, modifiedBefore) {
  if (modifiedAt(results) === modifiedBefore) return 0;
  if (JSON.parse(fs.readFileSync(results, "utf8")).summary.passed > 0) return 0;
  console.error("Error: no test passed. Does the filter match the name of a test? It is a Lua pattern, so write `.` for a space.");
  return 1;
}

const modifiedAt = (file) => fs.statSync(file, { throwIfNoEntry: false })?.mtimeMs;

// Returns the exit code. The tests replace the options, which stand for the system and for everything outside of this script.
function run(args, {
  sources = readMod(), env = readEnv(), system = { platform: process.platform, release: os.release() }, data = DATA,
  spawn = spawnSync, convertPath = toWindowsPath, linkLogin = linkPlayerData,
} = {}) {
  // Temporary code often starts without a lint run, so the check for this crash runs here too.
  const lateRequires = findLateRequires(sources);
  if (lateRequires.length > 0) {
    printFindings(lateRequires);
    console.error("Error: Factorio was not started, because the require above would crash it");
    return 1;
  }

  const [command, commandArgs] = commandFor(args, env.FACTORIO_PATH, isWsl(system) ? convertPath : undefined);
  if (command === "node.exe") env.PATH += ":/mnt/c/Program Files/nodejs";
  else if (system.platform !== "win32" && env.FACTORIO_PLAYER_DATA) linkLogin(env.FACTORIO_PLAYER_DATA);

  const results = path.join(data, "test-results.json");
  const modifiedBefore = modifiedAt(results);
  const { status, error } = spawn(command, commandArgs, { cwd: ROOT, env, stdio: "inherit" });
  if (error) throw error;
  if (status !== 0) return status ?? 1;
  return checkSomeTestPassed(results, modifiedBefore) || checkUnusedPrototypeFields(path.join(data, "factorio-current.log"));
}

module.exports = { DATA, commandFor, linkPlayerData, readEnv, run };

if (require.main === module) process.exitCode = run(process.argv.slice(2));
