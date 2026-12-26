const test = require("node:test");
const assert = require("node:assert/strict");
const { needsTests } = require("../../scripts/needs-tests.js");

test("only documentation needs no runtime tests", () => {
  assert.equal(needsTests(["README.md", "docs/adr/0001-x.md", "docs/image.png", "manual testing/m4.md", "planning/notes/a.txt"]), false);
});

test("every other file needs runtime tests, also next to documentation", () => {
  for (const file of ["squirrel_madness/control.lua", "package.json", ".github/workflows/checks.yml", "squirrel_madness/docs/a.lua", "docs.lua"]) {
    assert.equal(needsTests(["README.md", file]), true, file);
  }
});
