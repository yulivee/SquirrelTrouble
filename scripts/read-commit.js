// Returns the hash and the date of a commit, for the history of the dashboard.
const { execFileSync } = require("node:child_process");

// Tests replace `start`, which runs Git.
function readCommit(commit = "HEAD", start = execFileSync) {
  // In UTC, so that the dates of all commits can be compared as text.
  const [sha, date] = start("git", ["show", "-s", "--date=format-local:%Y-%m-%dT%H:%M:%SZ", "--format=%H %cd", commit], {
    encoding: "utf8",
    env: { ...process.env, TZ: "UTC" },
  }).trim().split(" ");
  return { sha, date };
}

module.exports = { readCommit };
