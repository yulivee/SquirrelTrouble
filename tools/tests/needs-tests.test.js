const test = require("node:test");
const assert = require("node:assert/strict");
const { listChangedFiles, needsTests } = require("../../scripts/needs-tests.js");

test("only documentation needs no runtime tests", () => {
  assert.equal(needsTests(["README.md", "docs/adr/0001-x.md", "docs/image.png", "manual testing/m4.md", "planning/notes/a.txt"]), false);
});

test("every other file needs runtime tests, also next to documentation", () => {
  for (const file of ["squirrel_madness/control.lua", "package.json", ".github/workflows/checks.yml", "squirrel_madness/docs/a.lua", "docs.lua", "a.md.lua"]) {
    assert.equal(needsTests(["README.md", file]), true, file);
  }
});

test("the changed files are all files between the base and the current commit, also with special names", () => {
  const calls = [];
  const git = (...call) => {
    calls.push(call);
    return "docs/größer als.md\0scripts/a.js\0";
  };
  assert.deepEqual(listChangedFiles("abc", git), ["docs/größer als.md", "scripts/a.js"]);
  // `-z` separates the names with a zero byte and does not quote them.
  assert.deepEqual(calls, [["git", ["diff", "--name-only", "--no-renames", "-z", "abc", "HEAD"], { encoding: "utf8" }]]);
});

test("a range without changes has no files", () => {
  assert.deepEqual(listChangedFiles("abc", () => ""), []);
});
