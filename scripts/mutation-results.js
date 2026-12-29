// Turns the JSON report of lua-mutation-test into our results, prints the score, and writes the results to a file:
// `mutation-results.js <report> <Lua file> <commit> <results file>`.
const fs = require("node:fs");

function summarize(report, code, file, commit) {
  // A change of `nil` to `nil` changes nothing, so no test can notice it.
  const mutants = report.results.filter((mutant) => mutant.original !== mutant.replacement);
  const failed = mutants.find(({ category }) => !["killed", "timed_out", "survived"].includes(category));
  if (failed) throw new Error(`line ${failed.line}: no result for a change, only "${failed.category}"`);

  const lines = code.split("\n");
  const survivors = mutants
    .filter((mutant) => mutant.category === "survived")
    .sort((a, b) => a.line - b.line || a.column - b.column || (a.id < b.id ? -1 : 1))
    .map(({ line, column, operator, original, replacement }) => ({
      line, column, code: lines[line - 1].trim(), operator, original, replacement,
    }));
  // They count as noticed, but many of them mean that the run itself got stuck.
  const timedOut = mutants.filter((mutant) => mutant.category === "timed_out").length;
  const noticed = mutants.length - survivors.length;
  // Rounded down, so that 79.96 % does not look like 80 %.
  const score = mutants.length === 0 ? 100 : Math.floor((noticed * 1000) / mutants.length) / 10;
  // One line number for each change, so that the mutation check can score a part of the script.
  const mutantLines = mutants.map(({ line }) => line).sort((a, b) => a - b);
  return { file, commit, score, mutants: mutants.length, noticed, timedOut, survivors, mutantLines };
}

const scoreLine = (results) =>
  `Mutation score: ${results.score} % (${results.noticed} of ${results.mutants} changes noticed, ${results.timedOut} by a timeout)`;

function main([report, file, commit, output], out = console) {
  const results = summarize(JSON.parse(fs.readFileSync(report, "utf8")), fs.readFileSync(file, "utf8"), file, commit);
  fs.writeFileSync(output, `${JSON.stringify(results, null, 2)}\n`);
  out.log(scoreLine(results));
}

module.exports = { main, scoreLine, summarize };

if (require.main === module) main(process.argv.slice(2));
