// Prints the results of the mutation tests of all scripts as one line of JSON, for the dashboard:
// `collect-mutation-metrics.js <folder with the results>`.
const { listLuaScripts, readResults } = require("./mutation-baseline.js");
const { readCommit } = require("./read-commit.js");

function summarize(results, scripts) {
  const missing = scripts.filter((file) => !results.has(file));
  if (missing.length > 0) throw new Error(`No results for ${missing.join(", ")}`);
  const entries = [...results.values()];
  const [sha, ...others] = new Set(entries.map((entry) => entry.commit));
  if (others.length > 0) throw new Error(`The results come from different commits: ${[sha, ...others].join(", ")}`);

  const sum = (key) => entries.reduce((total, entry) => total + entry[key], 0);
  const mutants = sum("mutants"), noticed = sum("noticed");
  return {
    sha,
    // Rounded down, like the score of each script.
    score: Math.floor((noticed * 1000) / mutants) / 10,
    mutants,
    noticed,
    timedOut: sum("timedOut"),
    details: entries.map(({ file, score, mutants, noticed, timedOut, survivors }) => ({
      file: file.replace("squirrel_madness/scripts/", ""), score, mutants, noticed, timedOut, survivors,
    })),
  };
}

module.exports = { summarize };

if (require.main === module) {
  const scripts = listLuaScripts();
  const metrics = summarize(readResults([process.argv[2]], scripts), scripts);
  console.log(JSON.stringify({ ...metrics, ...readCommit(metrics.sha) }));
}
