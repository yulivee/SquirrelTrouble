const test = require("node:test");
const assert = require("node:assert/strict");
const { readCommit } = require("../../scripts/read-commit.js");

const SHA = "1".repeat(40);

// Prints the hash and the date in UTC, as `git show` does, and records its call.
function fakeGit() {
  const calls = [];
  const start = (command, args, options) => {
    calls.push({ command, args, options });
    return `${SHA} 2026-12-28T14:00:00Z\n`;
  };
  return { calls, start };
}

test("the hash and the date of a commit come without the line break of Git", () => {
  assert.deepEqual(readCommit("main", fakeGit().start), { sha: SHA, date: "2026-12-28T14:00:00Z" });
});

test("Git prints the asked commit without its changes, and the date in UTC", () => {
  const { calls, start } = fakeGit();
  readCommit("main", start);
  const [{ command, args, options }] = calls;
  assert.deepEqual([command, ...args], [
    "git", "show", "-s", "--date=format-local:%Y-%m-%dT%H:%M:%SZ", "--format=%H %cd", "main",
  ]);
  // `format-local` uses the time zone of this variable. The other variables stay, because Git needs them.
  assert.deepEqual(options, { encoding: "utf8", env: { ...process.env, TZ: "UTC" } });
});

test("without a commit, the current one counts", () => {
  const { calls, start } = fakeGit();
  readCommit(undefined, start);
  assert.equal(calls[0].args.at(-1), "HEAD");
});
