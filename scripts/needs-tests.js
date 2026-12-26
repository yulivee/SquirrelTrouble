// Prints "true" when a commit range changes more than documentation: `needs-tests.js <base commit>`.
const { execFileSync } = require("node:child_process");

const DOCS = /^(docs|planning|manual testing)\/|\.md$/;

const needsTests = (files) => files.some((file) => !DOCS.test(file));

module.exports = { needsTests };

if (require.main === module) {
  // Without rename detection, a file that moves into docs/ still counts as removed code.
  const output = execFileSync("git", ["diff", "--name-only", "--no-renames", "-z", process.argv[2], "HEAD"], { encoding: "utf8" });
  console.log(needsTests(output.split("\0").filter(Boolean)));
}
