const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { main } = require("../../scripts/test-branches.js");

const MOD = {
  "control.lua": 'require("scripts.squirrels.flee")\n',
  "scripts/squirrels/flee.lua": "local x = 1\nif near then run() end\nwhile far do walk() end\n",
  "scripts/squirrels/hide.lua": "if seen then hide() end\n",
  "scripts/tests.lua": "if DEBUG then require('tests.a') end\n",
  "scripts/notes.txt": "if this were code",
};

const write = (folder, files) => {
  for (const [name, text] of Object.entries(files)) {
    fs.mkdirSync(path.dirname(path.join(folder, name)), { recursive: true });
    fs.writeFileSync(path.join(folder, name), text);
  }
};
const readFiles = (folder) => Object.fromEntries(Object.keys(MOD).map((name) => [name, fs.readFileSync(path.join(folder, name), "utf8")]));

// Stands in for a test run: it returns `status`, and writes the `ids` of the branches. An older run left its files behind.
function measure(t, { status = 0, ids } = {}) {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "branches-"));
  t.after(() => fs.rmSync(folder, { recursive: true }));
  const root = path.join(folder, "repo"), data = path.join(folder, "data");
  write(path.join(root, "squirrel_madness"), MOD);
  write(data, { "script-output/branches.txt": "1", "script-output/branches.info": "old", "branches-mod/old.lua": "" });
  const runs = [];
  const { mock } = t.mock.method(console, "error", () => {});
  const exitCode = main({
    root, data,
    runTests: (args) => {
      runs.push({ args, tested: readFiles(path.join(data, "branches-mod")) });
      if (ids) write(data, { "script-output/branches.txt": ids });
      return status;
    },
  });
  return { root, data, exitCode, runs, report: path.join(data, "script-output/branches.info"), errors: mock.calls.map(({ arguments: [line] }) => line) };
}

test("the tests run on a copy of the mod that records each condition, and the mod itself stays as it is", (t) => {
  const { root, data, exitCode, runs, errors } = measure(t, { ids: "1" });
  assert.deepEqual([exitCode, errors, runs.length], [0, [], 1]);
  const [{ args, tested }] = runs;
  assert.deepEqual(args, ["run", "--mod-path=../data/branches-mod"]);
  assert.equal(tested["scripts/squirrels/flee.lua"], "local x = 1\nif __branch(1, near) then run() end\nwhile __branch(2, far) do walk() end\n");
  assert.equal(tested["scripts/squirrels/hide.lua"], "if __branch(3, seen) then hide() end\n");
  assert.match(tested["control.lua"], /^__branches = .*function __branch\(.* end require\("scripts\.squirrels\.flee"\)\n$/);
  assert.match(tested["scripts/tests.lua"], /^if DEBUG then require\('tests\.a'\) end\n\nafter_all\([^]*"branches\.txt"/);
  assert.equal(tested["scripts/notes.txt"], MOD["scripts/notes.txt"]);
  assert.deepEqual(readFiles(path.join(root, "squirrel_madness")), MOD);
  assert.equal(fs.existsSync(path.join(data, "branches-mod/old.lua")), false);
});

test("the report names the outcomes of each condition that happened", (t) => {
  const { report } = measure(t, { ids: "1\n-1\n-3\n" });
  assert.equal(fs.readFileSync(report, "utf8"), [
    "SF:squirrel_madness/scripts/squirrels/flee.lua", "BRDA:2,1,0,1", "BRDA:2,1,1,1", "BRDA:3,2,0,0", "BRDA:3,2,1,0", "end_of_record",
    "SF:squirrel_madness/scripts/squirrels/hide.lua", "BRDA:1,3,0,0", "BRDA:1,3,1,1", "end_of_record", "",
  ].join("\n"));
});

test("a run that writes no branches is a failure, also when an older run wrote some", (t) => {
  const { data, exitCode, report, errors } = measure(t);
  assert.equal(exitCode, 1);
  assert.deepEqual(errors, [`Error: the test run wrote no branches to ${path.join(data, "script-output/branches.txt")}`]);
  assert.equal(fs.existsSync(report), false);
});

test("the branch coverage run keeps the exit code of failed tests, and leaves no old report behind", (t) => {
  const { exitCode, report, errors } = measure(t, { status: 3, ids: "1" });
  assert.deepEqual([exitCode, errors], [3, []]);
  assert.equal(fs.existsSync(report), false);
});
