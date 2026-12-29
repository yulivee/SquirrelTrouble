// Runs all runtime tests and writes branch coverage to ../.factorio-test/script-output/branches.info.
// This is a run of its own, because wrapped conditions change which lines count as covered.
const fs = require("node:fs");
const path = require("node:path");
const { RECORDER, WRITER, instrument, toLcov } = require("./branch-coverage.js");
const { DATA, run } = require("./test-factorio.js");

// Wraps all conditions in the given copy of the mod. Returns the {file, line} of each one.
function instrumentMod(copy) {
  const conditions = [];
  for (const name of fs.readdirSync(path.join(copy, "scripts"), { recursive: true })) {
    if (!name.endsWith(".lua") || name === "tests.lua") continue;
    const target = path.join(copy, "scripts", name);
    const { code, lines } = instrument(fs.readFileSync(target, "utf8"), conditions.length + 1);
    fs.writeFileSync(target, code);
    const file = `squirrel_madness/scripts/${name.replaceAll("\\", "/")}`;
    conditions.push(...lines.map((line) => ({ file, line })));
  }
  const control = path.join(copy, "control.lua");
  fs.writeFileSync(control, RECORDER + fs.readFileSync(control, "utf8"));
  fs.appendFileSync(path.join(copy, "scripts/tests.lua"), WRITER);
  return conditions;
}

// Returns the exit code.
function main({ runTests = run, root = path.join(__dirname, ".."), data = DATA } = {}) {
  const idsFile = path.join(data, "script-output/branches.txt");
  const report = path.join(data, "script-output/branches.info");
  const copy = path.join(data, "branches-mod");

  for (const old of [idsFile, report, copy]) fs.rmSync(old, { recursive: true, force: true });
  fs.cpSync(path.join(root, "squirrel_madness"), copy, { recursive: true });
  const conditions = instrumentMod(copy);

  // A relative path, because WSL starts the Windows version of Node, which reads absolute paths differently.
  const status = runTests(["run", `--mod-path=${path.relative(root, copy).replaceAll("\\", "/")}`]);
  if (status !== 0) return status;
  if (!fs.existsSync(idsFile)) {
    console.error(`Error: the test run wrote no branches to ${idsFile}`);
    return 1;
  }
  const ids = fs.readFileSync(idsFile, "utf8").trim().split("\n").map(Number);
  fs.writeFileSync(report, toLcov(conditions, ids));
  return 0;
}

module.exports = { main };

if (require.main === module) process.exitCode = main();
