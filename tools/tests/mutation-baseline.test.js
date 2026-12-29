const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { listLuaScripts, updateBaseline } = require("../../scripts/mutation-baseline.js");

const A = "squirrel_madness/scripts/a.lua";
const B = "squirrel_madness/scripts/b/module.lua";
const COMMIT = "1".repeat(40);
const LATER = "2".repeat(40);
const SURVIVOR = { line: 2, column: 8, code: "if a == nil then", operator: "op", original: "==", replacement: "<=" };

function results(file, score, more) {
  return { file, commit: COMMIT, score, mutants: 1000, noticed: score * 10, timedOut: 0, survivors: [SURVIVOR], ...more };
}

// `update` stores the results the way `gh run download` does, one folder for each script.
function inFolder(t) {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "mutation-"));
  t.after(() => fs.rmSync(folder, { recursive: true }));
  const baselineFile = path.join(folder, "baseline.json");
  let runs = 0;
  return {
    baselineFile,
    read: () => JSON.parse(fs.readFileSync(baselineFile, "utf8")),
    update(list, scripts = [A, B], nodeScripts) {
      const run = path.join(folder, `run-${(runs += 1)}`);
      fs.mkdirSync(run);
      list.forEach((result, index) => {
        fs.mkdirSync(path.join(run, `mutation-${index}`));
        fs.writeFileSync(path.join(run, `mutation-${index}`, "script.json"), JSON.stringify(result));
        fs.writeFileSync(path.join(run, `mutation-${index}`, "script.html"), "<html>");
      });
      return updateBaseline(baselineFile, scripts, [run], nodeScripts).join("\n");
    },
  };
}

test("the first run creates the baseline with the score, the survivors, and the commit of each script", (t) => {
  const { update, read } = inFolder(t);
  update([results(B, 90), results(A, 85)]);

  assert.deepEqual(read(), {
    [A]: { commit: COMMIT, score: 85, mutants: 1000, noticed: 850, timedOut: 0, survivors: [SURVIVOR] },
    [B]: { commit: COMMIT, score: 90, mutants: 1000, noticed: 900, timedOut: 0, survivors: [SURVIVOR] },
  });
  assert.deepEqual(Object.keys(read()), [A, B]);
});

test("a new run keeps why a survivor is harmless, also when its line moved, but not for another change", (t) => {
  const { baselineFile, update, read } = inFolder(t);
  update([results(A, 90)]);
  const baseline = read();
  baseline[A].survivors[0].harmless = "It is never nil.";
  fs.writeFileSync(baselineFile, JSON.stringify(baseline));

  const moved = { ...SURVIVOR, line: 9 };
  const others = [{ replacement: ">" }, { code: "if b == nil then" }, { column: 20 }, { original: "~=" }].map((change) => ({ ...moved, ...change }));
  update([results(A, 90, { commit: LATER, survivors: [moved, ...others] })]);
  assert.deepEqual(read()[A].survivors, [{ ...moved, harmless: "It is never nil." }, ...others]);
});

test("the results of a single script change only the entry of that script", (t) => {
  const { baselineFile, update, read } = inFolder(t);
  update([results(A, 85), results(B, 90)]);
  const before = read();

  const file = path.join(path.dirname(baselineFile), "a.json");
  fs.writeFileSync(file, JSON.stringify(results(A, 95, { commit: LATER, survivors: [] })));
  updateBaseline(baselineFile, [A, B], [file]);

  assert.deepEqual(read()[A], { commit: LATER, score: 95, mutants: 1000, noticed: 950, timedOut: 0, survivors: [] });
  assert.deepEqual(read()[B], before[B]);
});

test("a written reason stays while the score is below the target, and goes away when the script reaches it", (t) => {
  const { baselineFile, update, read } = inFolder(t);
  update([results(A, 70), results(B, 90)]);
  const baseline = read();
  baseline[A].reason = "Only the look of an effect changes.";
  fs.writeFileSync(baselineFile, JSON.stringify(baseline));

  assert.doesNotMatch(update([results(A, 79.9)]), /without a reason/);
  assert.equal(read()[A].reason, "Only the look of an effect changes.");

  assert.match(update([results(A, 80)]), /Only the look of an effect changes\./);
  assert.equal("reason" in read()[A], false);
});

test("the output names each script below the target that has no reason", (t) => {
  const output = inFolder(t).update([results(A, 79.9), results(B, 80)]);

  assert.match(output, new RegExp(`without a reason:\n  79\\.9 % +${A}`));
  assert.doesNotMatch(output, new RegExp(B));
});

test("the output shows how low the score can be when changes only ran into the time limit", (t) => {
  const { update, read } = inFolder(t);
  const output = update([results(A, 85, { timedOut: 60 }), results(B, 90)]);

  assert.equal(read()[A].timedOut, 60);
  assert.match(output, new RegExp(`time limit.*\n  60 of 1000 changes, score between 79 % and 85 %  ${A}`));
  assert.doesNotMatch(output, new RegExp(B));
});

test("the output names each script that the baseline does not hold yet", (t) => {
  assert.match(inFolder(t).update([results(A, 85)]), new RegExp(`Not in the baseline.*\n  ${B}`));
});

test("a script that no longer exists leaves the baseline", (t) => {
  const { update, read } = inFolder(t);
  update([results(A, 85), results(B, 90)]);

  assert.match(update([results(B, 90)], [B]), new RegExp(`Removed.*${A}`));
  assert.deepEqual(Object.keys(read()), [B]);
});

test("a Node script gets an entry only from its own results, and a later update of Lua scripts keeps its excuses", (t) => {
  const { baselineFile, update, read } = inFolder(t);
  const nodeScripts = ["scripts/a.js", "scripts/b.js"];
  assert.equal(update([results(A, 85), results(B, 90)], [A, B], nodeScripts), "Updated 2 of 2 scripts");

  assert.match(update([results("scripts/a.js", 70)], [A, B], nodeScripts), /^Updated 1 of 3 scripts\nBelow 80 % without a reason:\n  70\.0 %  scripts\/a\.js$/);
  const baseline = read();
  baseline["scripts/a.js"].reason = "Harmless.";
  fs.writeFileSync(baselineFile, JSON.stringify(baseline));

  assert.equal(update([results(A, 95)], [A, B], nodeScripts), "Updated 1 of 2 scripts");
  assert.deepEqual(read()["scripts/a.js"], baseline["scripts/a.js"]);
  assert.match(update([results(A, 95)], [A, B], ["scripts/b.js"]), /Removed.*scripts\/a\.js/);
});

test("each survivor has its own line in the file, so that a diff shows which ones came and went", (t) => {
  const { baselineFile, update } = inFolder(t);
  update([results(A, 85, { survivors: [SURVIVOR, { ...SURVIVOR, line: 3 }] })]);

  assert.equal(fs.readFileSync(baselineFile, "utf8"), [
    "{", `  "${A}": {`, `    "commit": "${COMMIT}",`, '    "score": 85,', '    "mutants": 1000,', '    "noticed": 850,', '    "timedOut": 0,', '    "survivors": [',
    `      ${JSON.stringify(SURVIVOR)},`, `      ${JSON.stringify({ ...SURVIVOR, line: 3 })}`, "    ]", "  }", "}", "",
  ].join("\n"));
});

test("results that do not fit into the baseline are an error and change nothing", (t) => {
  const { baselineFile, update } = inFolder(t);
  update([results(A, 85)]);
  const before = fs.readFileSync(baselineFile, "utf8");

  assert.throws(() => update([results(A, 90, { commit: `${COMMIT}-dirty` })]), /uncommitted changes/);
  assert.throws(() => update([results(A, 90, { timedOut: undefined })]), /old version/);
  assert.throws(() => update([results(A, 90), results(A, 91)]), /two results/);
  assert.throws(() => update([results("squirrel_madness/scripts/old.lua", 90)]), /old\.lua/);
  assert.throws(() => update([]), /No results/);
  assert.equal(fs.readFileSync(baselineFile, "utf8"), before);
});

test("every script of the mod is measured, except the constants and the list of the test files", () => {
  const scripts = listLuaScripts();

  assert.ok(scripts.every((file) => file.endsWith(".lua")));
  assert.deepEqual(scripts, [...scripts].sort());
  assert.ok(scripts.includes("squirrel_madness/scripts/runtime.lua"));
  assert.ok(scripts.includes("squirrel_madness/scripts/squirrels/flee.lua"));
  assert.ok(!scripts.includes("squirrel_madness/scripts/constants.lua"));
  assert.ok(!scripts.includes("squirrel_madness/scripts/tests.lua"));
});

test("the output holds only the number of scripts when nothing else is to do", (t) => {
  assert.equal(inFolder(t).update([results(A, 90), results(B, 80)]), "Updated 2 of 2 scripts");
});

test("the weakest script comes first, and so does the one with the largest share of timeouts", (t) => {
  const C = "squirrel_madness/scripts/c.lua";
  const list = [results(A, 70, { timedOut: 20 }), results(B, 9, { timedOut: 5, mutants: 100, noticed: 9 }), results(C, 75, { timedOut: 30 })];
  assert.equal(inFolder(t).update(list, [A, B, C]), [
    "Updated 3 of 3 scripts",
    "Below 80 % without a reason:", `   9.0 %  ${B}`, `  70.0 %  ${A}`, `  75.0 %  ${C}`,
    "Changes that only ran into the time limit, so the real score can be lower:",
    `  5 of 100 changes, score between 4 % and 9 %  ${B}`,
    `  30 of 1000 changes, score between 72 % and 75 %  ${C}`,
    `  20 of 1000 changes, score between 68 % and 70 %  ${A}`,
  ].join("\n"));
});
