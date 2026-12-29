// Writes the results of mutation tests into tools/mutation-baseline.json: `mutation-baseline.js <JSON file or folder>...`.
//
// It replaces the entry of each script that has new results, and keeps all others. It also keeps the reason that somebody
// wrote into an entry, until the script reaches the target, and the text in `harmless` of a survivor.
// Every Lua script belongs into the baseline. A Node script needs an entry only when it holds an excuse for a survivor.
// `--list` prints every Lua script that belongs into the baseline, as a JSON list.
const fs = require("node:fs");
const path = require("node:path");
const { listNodeScripts } = require("./test-mutation.js");

const TARGET = 80;
const ROOT = path.join(__dirname, "..");
const SCRIPTS = "squirrel_madness/scripts";
const BASELINE = path.join(ROOT, "tools", "mutation-baseline.json");
// The tests calculate with the constants, so they pass with other values too.
const LEFT_OUT = ["constants.lua", "tests.lua"];

function listLuaScripts() {
  return fs
    .readdirSync(path.join(ROOT, SCRIPTS), { recursive: true })
    .map((name) => name.replaceAll("\\", "/"))
    .filter((name) => name.endsWith(".lua") && !LEFT_OUT.includes(name))
    .map((name) => `${SCRIPTS}/${name}`)
    .sort();
}

function findJsonFiles(input) {
  if (!fs.statSync(input).isDirectory()) return [input];
  return fs
    .readdirSync(input, { recursive: true })
    .filter((name) => name.endsWith(".json"))
    .map((name) => path.join(input, name));
}

function readResults(inputs, scripts) {
  const results = new Map();
  for (const source of inputs.flatMap(findJsonFiles)) {
    const result = JSON.parse(fs.readFileSync(source, "utf8"));
    if (!scripts.includes(result.file)) throw new Error(`${source}: ${result.file} does not belong into the baseline`);
    if (result.commit.endsWith("-dirty")) throw new Error(`${source}: measured with uncommitted changes. Commit them and measure again`);
    // Such a run counted changes as noticed when only its own output blocked the tests.
    if (result.timedOut === undefined) throw new Error(`${source}: measured with an old version of the mutation tests. Measure again`);
    if (results.has(result.file)) throw new Error(`${source}: there are two results for ${result.file}`);
    results.set(result.file, result);
  }
  if (results.size === 0) throw new Error(`No results in ${inputs.join(", ")}`);
  return results;
}

// Returns why a survivor is harmless, or undefined. It compares the code and not the line number, because other changes move the line.
function findHarmless(entry, survivor) {
  const isSame = (known) => ["code", "column", "original", "replacement"].every((key) => known[key] === survivor[key]);
  return entry?.survivors?.find((known) => known.harmless && isSame(known))?.harmless;
}

// Each survivor gets one line, so that a diff shows which ones came and went.
function format(baseline) {
  const entries = Object.keys(baseline).sort().map((file) => {
    const { survivors, ...values } = baseline[file];
    const rows = Object.entries(values).map(([key, value]) => `    ${JSON.stringify(key)}: ${JSON.stringify(value)}`);
    const list = survivors.map((survivor) => `\n      ${JSON.stringify(survivor)}`).join(",");
    rows.push(`    "survivors": [${list}${list && "\n    "}]`);
    return `  ${JSON.stringify(file)}: {\n${rows.join(",\n")}\n  }`;
  });
  return `{\n${entries.join(",\n")}\n}\n`;
}

// Returns the lines to print. The baseline must hold all `scripts`, and can hold `nodeScripts`.
function updateBaseline(baselineFile, scripts, inputs, nodeScripts = []) {
  const known = [...scripts, ...nodeScripts];
  const results = readResults(inputs, known);
  const baseline = fs.existsSync(baselineFile) ? JSON.parse(fs.readFileSync(baselineFile, "utf8")) : {};
  const output = [];

  for (const file of Object.keys(baseline).filter((name) => !known.includes(name))) {
    delete baseline[file];
    output.push(`Removed, because the script no longer exists: ${file}`);
  }
  for (const [file, { commit, score, mutants, noticed, timedOut, survivors }] of results) {
    const { reason } = baseline[file] ?? {};
    const explained = survivors.map((survivor) => {
      const harmless = findHarmless(baseline[file], survivor);
      return harmless ? { ...survivor, harmless } : survivor;
    });
    baseline[file] = { commit, score, mutants, noticed, timedOut, survivors: explained };
    if (reason && score < TARGET) baseline[file].reason = reason;
    else if (reason) output.push(`Removed the reason of ${file}, because it reached ${TARGET} %: ${reason}`);
  }
  fs.writeFileSync(baselineFile, format(baseline));
  // A Node script normally has no entry, so it counts only when it has new results.
  const expected = known.filter((file) => scripts.includes(file) || results.has(file));
  output.push(`Updated ${results.size} of ${expected.length} scripts`);

  const missing = scripts.filter((file) => !baseline[file]);
  if (missing.length > 0) output.push("Not in the baseline yet:", ...missing.map((file) => `  ${file}`));
  const weak = Object.keys(baseline)
    .filter((file) => baseline[file].score < TARGET && !baseline[file].reason)
    .sort((a, b) => baseline[a].score - baseline[b].score);
  if (weak.length > 0) {
    output.push(`Below ${TARGET} % without a reason:`, ...weak.map((file) => `  ${baseline[file].score.toFixed(1).padStart(4)} %  ${file}`));
  }
  // A change that ran into the time limit counts as noticed, but this does not prove that a test noticed it.
  const uncertain = Object.keys(baseline)
    .filter((file) => baseline[file].timedOut > 0)
    .sort((a, b) => baseline[b].timedOut / baseline[b].mutants - baseline[a].timedOut / baseline[a].mutants);
  if (uncertain.length > 0) output.push("Changes that only ran into the time limit, so the real score can be lower:");
  for (const file of uncertain) {
    const { score, mutants, noticed, timedOut } = baseline[file];
    const lowest = Math.floor(((noticed - timedOut) * 1000) / mutants) / 10;
    output.push(`  ${timedOut} of ${mutants} changes, score between ${lowest} % and ${score} %  ${file}`);
  }
  return output;
}

module.exports = { BASELINE, TARGET, findHarmless, listLuaScripts, readResults, updateBaseline };

if (require.main === module) {
  const args = process.argv.slice(2);
  if (args.length === 0) {
    console.error("Usage: mutation-baseline.js <JSON file or folder>... | --list");
    process.exitCode = 1;
  } else if (args[0] === "--list") {
    console.log(JSON.stringify(listLuaScripts()));
  } else {
    console.log(updateBaseline(BASELINE, listLuaScripts(), args, listNodeScripts()).join("\n"));
  }
}
