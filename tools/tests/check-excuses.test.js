const test = require("node:test");
const assert = require("node:assert/strict");
const { check, findExcuses } = require("../../scripts/check-excuses.js");

const A = "squirrel_madness/scripts/a.lua";
const LABEL = "harmless-approved";
const survivor = { line: 7, column: 6, code: "if a == nil then", original: "==", replacement: "<=" };
const harmless = { ...survivor, harmless: "It is never nil." };
const baseline = (survivors, more) => ({ [A]: { score: 90, survivors, ...more } });

// Answers `gh api` for pull request 5 like GitHub, with its labels and comments. Any other call is an error.
function pullRequest() {
  const state = { labels: [], comments: [] };
  const issues = "repos/{owner}/{repo}/issues";
  const rows = (list) => list.map((row) => `${row}\n`).join("");
  const readBody = (args) => {
    assert.equal(args[0], "--raw-field");
    assert.match(args[1], /^body=/);
    return args[1].slice("body=".length);
  };
  const gh = (option, ...rest) => {
    const [method, url, ...args] = option === "--method" ? rest : ["GET", ...rest];
    const id = Number(url.split("/").at(-1));
    if (method === "GET") assert.equal(option, "--paginate");
    switch (`${method} ${url.replace(/\/comments\/\d+$/, "/comments/ID")}`) {
      case `GET ${issues}/5/labels`:
        assert.deepEqual(args, ["--jq", ".[].name"]);
        return rows(state.labels);
      case `DELETE ${issues}/5/labels/harmless-approved`:
        // GitHub answers with an error when the label is missing.
        assert.ok(state.labels.includes("harmless-approved"));
        state.labels = state.labels.filter((label) => label !== "harmless-approved");
        return "";
      case `GET ${issues}/5/comments`:
        assert.deepEqual(args, ["--jq", '.[] | select(.user.login == "github-actions[bot]") | {id, body}']);
        return rows(state.comments.map((comment) => JSON.stringify(comment)));
      case `POST ${issues}/5/comments`:
        state.comments.push({ id: state.comments.length + 1, body: readBody(args) });
        return "";
      case `PATCH ${issues}/comments/ID`:
        state.comments.find((comment) => comment.id === id).body = readBody(args);
        return "";
      case `DELETE ${issues}/comments/ID`:
        state.comments = state.comments.filter((comment) => comment.id !== id);
        return "";
      default:
        throw new Error(`Unknown call: ${method} ${url}`);
    }
  };
  const start = (after, before = baseline([survivor])) => check(before, after, 5, "owner", gh);
  return { state, start, run: (...args) => start(...args).passed };
}

test("a pull request without a new excuse passes and gets no comment", () => {
  const { state, run } = pullRequest();
  assert.equal(run(baseline([survivor])), true);
  assert.deepEqual(state.comments, []);
});

test("an excuse that main already has is not new, also when its line moved", () => {
  assert.deepEqual(findExcuses(baseline([harmless]), baseline([{ ...harmless, line: 20 }])), []);
});

test("a new or changed text of a survivor is an excuse, and so is one in a new script", () => {
  assert.equal(findExcuses(baseline([survivor]), baseline([harmless])).length, 1);
  assert.equal(findExcuses(baseline([harmless]), baseline([{ ...harmless, harmless: "Other." }])).length, 1);
  assert.equal(findExcuses({}, baseline([harmless])).length, 1);
});

test("a reason for a whole script is an excuse when it is new, and when it now covers a lower score", () => {
  const weak = (score) => baseline([], { score, reason: "Harmless." });
  assert.equal(findExcuses(baseline([], { score: 70 }), weak(70)).length, 1);
  assert.equal(findExcuses(weak(70), weak(65)).length, 1);
  assert.equal(findExcuses({}, weak(70)).length, 1);
  assert.deepEqual(findExcuses(weak(70), weak(70)), []);
  assert.deepEqual(findExcuses(weak(70), weak(75)), []);
});

test("a new excuse blocks until somebody sets the label, and the comment names the owner, the change, and the text", () => {
  const { state, run } = pullRequest();
  assert.equal(run(baseline([harmless])), false);
  assert.equal(state.comments.length, 1);
  for (const text of ["@owner", LABEL, `${A}:7`, "if a == nil then", "==", "<=", "It is never nil."]) assert.ok(state.comments[0].body.includes(text), text);

  state.labels.push(LABEL, "other");
  assert.equal(run(baseline([harmless])), true);
  assert.deepEqual(state.labels, [LABEL, "other"]);
  assert.equal(state.comments.length, 1);
});

test("the comment lists each excuse, also for a whole script and for removed code, and the log lists them too", () => {
  const { state, start } = pullRequest();
  const removed = { ...harmless, line: 9, replacement: "", harmless: "It only\n  saves time." };
  const { lines } = start(baseline([harmless, removed], { score: 70, reason: "All are harmless." }));
  assert.equal(state.comments[0].body.split("\n\n").slice(2).join("\n\n"), [
    `- \`${A}\`, whole script with 70 %`,
    "  - Reason: `All are harmless.`",
    `- \`${A}:7\`: \`if a == nil then\``,
    "  - Change that no test notices: `==` to `<=`",
    "  - Reason: `It is never nil.`",
    `- \`${A}:9\`: \`if a == nil then\``,
    "  - Change that no test notices: `==` to nothing",
    "  - Reason: `It only saves time.`",
    "",
    "To approve all of them, add the label `harmless-approved`. Until then, this pull request cannot be merged. When the reasons change, the label is removed.",
  ].join("\n"));
  assert.deepEqual(lines, [
    `${A}  All are harmless.`, `${A}:7  It is never nil.`, `${A}:9  It only\n  saves time.`,
    "New excuses: 3. Somebody must check them and add the label harmless-approved",
  ]);
  state.labels.push(LABEL);
  assert.equal(start(baseline([harmless])).passed, false);
  assert.deepEqual(start(baseline([survivor])).lines, ["New excuses: 0"]);
});

test("the approval ends when the excuses change, and the same comment shows the new ones", () => {
  const { state, run } = pullRequest();
  run(baseline([harmless]));
  state.labels.push(LABEL, "other");
  assert.equal(run(baseline([{ ...harmless, harmless: "A new text." }])), false);
  assert.deepEqual(state.labels, ["other"]);
  assert.equal(state.comments.length, 1);
  assert.match(state.comments[0].body, /A new text\./);
});

test("a label from before the comment approves nothing", () => {
  const { state, run } = pullRequest();
  state.labels.push(LABEL);
  assert.equal(run(baseline([harmless])), false);
  assert.deepEqual(state.labels, []);
});

test("the comment goes away with the last excuse, and comments about other things stay", () => {
  const { state, run } = pullRequest();
  state.comments.push({ id: 99, body: "Something else" });
  run(baseline([harmless]));
  assert.equal(run(baseline([survivor])), true);
  assert.deepEqual(state.comments, [{ id: 99, body: "Something else" }]);
});

test("the texts of an excuse cannot notify anybody or hide parts of the comment", () => {
  const { state, run } = pullRequest();
  run(baseline([{ ...harmless, harmless: "`@somebody` <!-- hidden" }]));
  assert.match(state.comments[0].body, /`'@somebody' <!-- hidden`/);
});
