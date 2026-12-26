// Runs all runtime tests and writes branch coverage to ../.factorio-test/script-output/branches.info.
// This is a run of its own, because wrapped conditions change which lines count as covered.
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const { RECORDER, WRITER, instrument, toLcov } = require("./branch-coverage.js");

const DATA = path.join(__dirname, "../../.factorio-test");
const IDS = path.join(DATA, "script-output/branches.txt");
const REPORT = path.join(DATA, "script-output/branches.info");
const COPY = path.join(DATA, "branches-mod");

for (const old of [IDS, REPORT, COPY]) fs.rmSync(old, { recursive: true, force: true });
fs.cpSync(path.join(__dirname, "../squirrel_madness"), COPY, { recursive: true });

const conditions = [];
for (const name of fs.readdirSync(path.join(COPY, "scripts"), { recursive: true })) {
  if (!name.endsWith(".lua") || name === "tests.lua") continue;
  const target = path.join(COPY, "scripts", name);
  const { code, lines } = instrument(fs.readFileSync(target, "utf8"), conditions.length + 1);
  fs.writeFileSync(target, code);
  const file = `squirrel_madness/scripts/${name.replaceAll("\\", "/")}`;
  conditions.push(...lines.map((line) => ({ file, line })));
}
const control = path.join(COPY, "control.lua");
fs.writeFileSync(control, RECORDER + fs.readFileSync(control, "utf8"));
fs.appendFileSync(path.join(COPY, "scripts/tests.lua"), WRITER);

const { status } = spawnSync(
  process.execPath,
  // A relative path, because WSL starts the Windows version of Node, which reads absolute paths differently.
  [path.join(__dirname, "test-factorio.js"), "run", "--mod-path=../.factorio-test/branches-mod"],
  { stdio: "inherit" }
);
if (status !== 0) process.exit(status ?? 1);
if (!fs.existsSync(IDS)) {
  console.error(`Error: the test run wrote no branches to ${IDS}`);
  process.exit(1);
}
const ids = fs.readFileSync(IDS, "utf8").trim().split("\n").map(Number);
fs.writeFileSync(REPORT, toLcov(conditions, ids));
