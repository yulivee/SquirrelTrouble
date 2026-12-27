// PROTOTYPE for issue #164: sums up the logs of prototype-164-all.sh. Usage: node scripts/prototype-164-report.js <P164_OUT>
const fs = require("node:fs");
const path = require("node:path");

const dir = process.argv[2];
const files = fs.readdirSync(dir);
const read = (file) => fs.readFileSync(path.join(dir, file), "utf8");
const median = (list) => {
  const sorted = [...list].sort((a, b) => a - b);
  const middle = sorted.length / 2;
  return (sorted[Math.floor(middle)] + sorted[Math.ceil(middle) - 1]) / 2;
};
const add = (groups, key, value) => (groups[key] ??= []).push(value);
function print(title, groups) {
  console.log(`\n${title}: median (min to max), n`);
  for (const key of Object.keys(groups).sort((a, b) => a.localeCompare(b, "en", { numeric: true }))) {
    const list = groups[key];
    console.log(`${key.padEnd(44)} ${median(list).toFixed(4)} (${Math.min(...list).toFixed(4)} to ${Math.max(...list).toFixed(4)}) n=${list.length}`);
  }
}

const updates = {};
for (const file of files.filter((name) => /^update-.*\.out$/.test(name))) {
  for (const match of read(file).matchAll(/avg: ([\d.]+) ms/g)) add(updates, file.slice(7, -6), Number(match[1]));
}
print("Update time in ms per tick (average of 2000 ticks)", updates);

const frames = {};
for (const file of files.filter((name) => /^frame-.*\.csv$/.test(name))) {
  const [header, ...rows] = read(file).trim().split("\n").map((line) => line.split(","));
  for (const column of ["prepare", "cpu-render", "gpu-frame", "draw-call-count"]) {
    // The first 30 frames load textures.
    const values = rows.slice(30).map((row) => Number(row[header.indexOf(column)])).filter(Number.isFinite);
    add(frames, `${column} ${file.slice(6, -6)}`, median(values));
  }
}
print("Frame time in ms (median of the frames of a run)", frames);

const transitions = {};
for (const file of files.filter((name) => /^transition.*\.log$/.test(name))) {
  const runs = {};
  for (const match of read(file).matchAll(/P164 transition (.*) round=\d+ Duration: ([\d.]+)ms/g)) add(runs, match[1], 1000 * match[2]);
  for (const key in runs) add(transitions, key, median(runs[key]));
}
print("Transition in microseconds per feeder (median of 20 rounds)", transitions);
