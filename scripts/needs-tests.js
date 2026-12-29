// Prints "true" when a commit range changes more than documentation: `needs-tests.js <base commit>`.
const { execFileSync } = require("node:child_process");

const DOCS = /^(docs|planning|manual testing)\/|\.md$/;

const needsTests = (files) => files.some((file) => !DOCS.test(file));

// Tests replace `start`, which runs Git.
function listChangedFiles(base, start = execFileSync) {
  // Without rename detection, a file that moves into docs/ still counts as removed code.
  const output = start("git", ["diff", "--name-only", "--no-renames", "-z", base, "HEAD"], { encoding: "utf8" });
  return output.split("\0").filter(Boolean);
}

module.exports = { listChangedFiles, needsTests };

if (require.main === module) console.log(needsTests(listChangedFiles(process.argv[2])));
