// Fails when a pull request adds an excuse for weak tests to tools/mutation-baseline.json and nobody approved it yet:
// `check-excuses.js <commit to compare with> <number of the pull request>`. An excuse is the text in `harmless` of a
// survivor, or the `reason` of a whole script. A comment on the pull request lists the new excuses, and a label approves them.
// Only GitHub Actions runs it, because it writes to the pull request.
const { execFileSync } = require("node:child_process");
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const { BASELINE, findHarmless } = require("./mutation-baseline.js");

const LABEL = "harmless-approved";
const MARKER = "<!-- mutation-excuses";

// `before` and `after` are the baselines without and with the pull request.
function findExcuses(before, after) {
  return Object.entries(after).flatMap(([file, entry]) => {
    const old = before[file];
    const excuses = entry.survivors
      .filter((survivor) => survivor.harmless && findHarmless(old, survivor) !== survivor.harmless)
      .map(({ line, column, code, original, replacement, harmless }) => ({ file, line, column, code, original, replacement, text: harmless }));
    // The mutation check accepts the score in the baseline, so a lower score needs a new approval.
    const isNew = entry.reason && (entry.reason !== old?.reason || entry.score < old.score);
    return isNew ? [{ file, score: entry.score, text: entry.reason }, ...excuses] : excuses;
  });
}

// As code, a text notifies nobody and hides nothing.
const quote = (text) => `\`${text.replaceAll("`", "'").replace(/\s+/g, " ")}\``;

function writeComment(excuses, id, owner) {
  const items = excuses.map(({ file, line, score, code, original, replacement, text }) => line === undefined
    ? `- ${quote(file)}, whole script with ${score} %\n  - Reason: ${quote(text)}`
    : `- ${quote(`${file}:${line}`)}: ${quote(code)}\n  - Change that no test notices: ${quote(original)} to ${replacement === "" ? "nothing" : quote(replacement)}\n  - Reason: ${quote(text)}`);
  return [
    `${MARKER} ${id} -->`,
    `@${owner} This pull request excuses changes to the code that no test notices. Please check whether each reason is true.`,
    items.join("\n"),
    `To approve all of them, add the label ${quote(LABEL)}. Until then, this pull request cannot be merged. When the reasons change, the label is removed.`,
  ].join("\n\n");
}

// Returns whether the pull request may be merged. The comment also stores which excuses the label approves.
function review(excuses, github, owner) {
  const comment = github.readComments().find(({ body }) => body.startsWith(MARKER));
  if (excuses.length === 0) {
    if (comment) github.deleteComment(comment.id);
    return true;
  }
  // Without the line, because other changes move it.
  const id = createHash("sha256").update(JSON.stringify(excuses.map(({ line, ...excuse }) => excuse))).digest("hex");
  const approved = github.readLabels().includes(LABEL);
  if (comment?.body.startsWith(`${MARKER} ${id} `)) return approved;

  if (approved) github.removeLabel(LABEL);
  const body = writeComment(excuses, id, owner);
  if (comment) github.editComment(comment.id, body);
  else github.addComment(body);
  return false;
}

// `gh` runs `gh api` with the given arguments and returns its output.
function connect(number, gh) {
  const issues = "repos/{owner}/{repo}/issues";
  const own = '.[] | select(.user.login == "github-actions[bot]") | {id, body}';
  return {
    readLabels: () => gh("--paginate", `${issues}/${number}/labels`, "--jq", ".[].name").split("\n"),
    removeLabel: (name) => gh("--method", "DELETE", `${issues}/${number}/labels/${name}`),
    readComments: () => gh("--paginate", `${issues}/${number}/comments`, "--jq", own).split("\n").filter(Boolean).map((row) => JSON.parse(row)),
    addComment: (body) => gh("--method", "POST", `${issues}/${number}/comments`, "--raw-field", `body=${body}`),
    editComment: (id, body) => gh("--method", "PATCH", `${issues}/comments/${id}`, "--raw-field", `body=${body}`),
    deleteComment: (id) => gh("--method", "DELETE", `${issues}/comments/${id}`),
  };
}

// Returns whether the pull request may be merged, and the lines to print.
function check(before, after, number, owner, gh) {
  const excuses = findExcuses(before, after);
  const passed = review(excuses, connect(number, gh), owner);
  const lines = excuses.map(({ file, line, text }) => `${file}${line === undefined ? "" : `:${line}`}  ${text}`);
  lines.push(`New excuses: ${excuses.length}${passed ? "" : `. Somebody must check them and add the label ${LABEL}`}`);
  return { passed, lines };
}

module.exports = { check, findExcuses };

if (require.main === module) {
  const [base, number] = process.argv.slice(2);
  const before = JSON.parse(execFileSync("git", ["show", `${base}:tools/mutation-baseline.json`], { encoding: "utf8", maxBuffer: 1024 ** 3 }));
  const after = JSON.parse(fs.readFileSync(BASELINE, "utf8"));
  const gh = (...args) => execFileSync("gh", ["api", ...args], { encoding: "utf8" });
  const { passed, lines } = check(before, after, number, process.env.GITHUB_REPOSITORY_OWNER, gh);
  console.log(lines.join("\n"));
  if (!passed) process.exitCode = 1;
}
