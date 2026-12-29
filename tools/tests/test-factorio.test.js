const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { commandFor, linkPlayerData, readEnv, run } = require("../../scripts/test-factorio.js");

const CLI = "node_modules/factorio-test-cli/cli.js";
const ARGS = ["run", "--factorio-args", "--verbose", "--", "a filter"];
const REST = ARGS.slice(1);
const toWindowsPath = (file) => file.replace("/mnt/c/", "C:\\").replaceAll("/", "\\");

// [system, FACTORIO_PATH, wslpath, command]
const SYSTEMS = [
  ["Windows", "C:/Factorio/factorio.exe", undefined, [process.execPath, [CLI, "run", "--factorio-path", "C:/Factorio/factorio.exe", ...REST]]],
  ["WSL with the Factorio of Windows", "/mnt/c/Program Files/factorio.exe", toWindowsPath, ["node.exe", [CLI, "run", "--factorio-path", "C:\\Program Files\\factorio.exe", ...REST]]],
  ["WSL with the Factorio of Linux", "/home/me/factorio", toWindowsPath, [process.execPath, [CLI, "run", "--factorio-path", "/home/me/factorio", ...REST]]],
  ["Linux", "/home/me/factorio", undefined, [process.execPath, [CLI, "run", "--factorio-path", "/home/me/factorio", ...REST]]],
  ["a system without FACTORIO_PATH", undefined, toWindowsPath, [process.execPath, [CLI, ...ARGS]]],
];

for (const [system, factorio, convert, command] of SYSTEMS) {
  test(`starts FactorioTest on ${system}`, () => {
    assert.deepEqual(commandFor(ARGS, factorio, convert), command);
  });
}

test(".env.local wins over a system variable", () => {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "env-"));
  const file = path.join(folder, ".env.local");
  process.env.SQUIRREL_TEST = "from the system";
  try {
    fs.writeFileSync(file, '# my Factorio\nSQUIRREL_TEST="from the file"\n');
    assert.equal(readEnv(file).SQUIRREL_TEST, "from the file");
    assert.equal(readEnv(path.join(folder, "missing")).SQUIRREL_TEST, "from the system");
  } finally {
    delete process.env.SQUIRREL_TEST;
    fs.rmSync(folder, { recursive: true });
  }
});

const FACTORIO = "/games/factorio";
const ALL_FIELDS_USED = "Checking unused prototype data\nFinished checking unused prototype data\n";
const WINDOWS = { platform: "win32", release: "10.0.26100" };
const WSL = { platform: "linux", release: "6.6.87.2-microsoft-standard-WSL2" };
const LINUX = { platform: "linux", release: "6.8.0-60-generic" };

// The rules for Lua code need this file.
const SOURCES = { "scripts/storage.lua": "local TABLES, NUMBERS = {}, {}" };

const captured = (t, method) => {
  const { mock } = t.mock.method(console, method, () => {});
  return () => mock.calls.map(({ arguments: [line] }) => line).join("\n");
};

// Stands in for FactorioTest: it writes the results and the log of Factorio, where a real run writes them. With `passed: null`, it writes no results.
function setUp(t, { passed = 1, log = ALL_FIELDS_USED, status = 0, error, ...options } = {}) {
  const data = fs.mkdtempSync(path.join(os.tmpdir(), "factorio-test-"));
  t.after(() => fs.rmSync(data, { recursive: true }));
  const started = [], linked = [];
  const spawn = (command, args, spawnOptions) => {
    started.push({ command, args, options: spawnOptions });
    if (passed !== null) fs.writeFileSync(path.join(data, "test-results.json"), JSON.stringify({ summary: { passed } }));
    fs.writeFileSync(path.join(data, "factorio-current.log"), log);
    return { status, error };
  };
  const output = captured(t, "log"), errors = captured(t, "error");
  const start = (args = ["run"]) => run(args, {
    sources: SOURCES, env: { FACTORIO_PATH: FACTORIO }, system: LINUX, data, spawn, convertPath: toWindowsPath,
    linkLogin: (source) => linked.push(source), ...options,
  });
  return { data, started, linked, output, errors, start };
}

test("a run in which a test passed is a success and prints nothing of its own", (t) => {
  const { start, started, output, errors } = setUp(t);
  assert.equal(start(["run", "a filter"]), 0);
  assert.equal(started.length, 1);
  const [{ command, args, options }] = started;
  assert.deepEqual([command, args], [process.execPath, [CLI, "run", "--factorio-path", FACTORIO, "a filter"]]);
  assert.deepEqual(options, { cwd: path.join(__dirname, "../.."), env: { FACTORIO_PATH: FACTORIO }, stdio: "inherit" });
  assert.deepEqual([output(), errors()], ["", ""]);
});

test("a run in which no test passed is a failure", (t) => {
  const { start, errors } = setUp(t, { passed: 0 });
  assert.equal(start(), 1);
  assert.match(errors(), /^Error: no test passed\. Does the filter match/);
});

test("a run without new results, as after the watch mode, does not judge the old ones", (t) => {
  const { data, start } = setUp(t, { passed: null });
  fs.writeFileSync(path.join(data, "test-results.json"), '{"summary":{"passed":0}}');
  assert.equal(start(), 0);
});

test("a run without any results file is no failure", (t) => {
  assert.equal(setUp(t, { passed: null }).start(), 0);
});

test("a prototype field that Factorio does not use is a failure, and the output names each one", (t) => {
  const unused = ["Value ROOT.recipe.nut-feed.colour was not used.", "Value ROOT.item.acorn.stack was not used."];
  const { start, output, errors } = setUp(t, { log: `1.0 ${unused[0]}\n1.1 Loading\n1.2 ${unused[1]}\n${ALL_FIELDS_USED}` });
  assert.equal(start(), 1);
  assert.equal(output(), unused.join("\n"));
  assert.equal(errors(), "Error: Factorio does not use the prototype fields above");
});

test("a log without the check for unused prototype fields is a failure", (t) => {
  const { data, start, errors } = setUp(t, { log: "Checking unused prototype data\n" });
  assert.equal(start(), 1);
  assert.equal(errors(), `Error: no check for unused prototype fields in ${path.join(data, "factorio-current.log")}`);
});

test("a run that fails keeps its exit code, also when tests passed", (t) => {
  assert.equal(setUp(t, { status: 3 }).start(), 3);
});

test("a run that a signal stopped is a failure", (t) => {
  assert.equal(setUp(t, { status: null }).start(), 1);
});

test("a program that cannot start is an error", (t) => {
  const { start } = setUp(t, { status: null, error: new Error("spawn node.exe ENOENT") });
  assert.throws(() => start(), /ENOENT/);
});

test("a require that would crash Factorio stops the run before the start", (t) => {
  const { start, started, output, errors } = setUp(t, { sources: { ...SOURCES, "control.lua": 'function on_tick()\n  require("scripts.a")\nend\n' } });
  assert.equal(start(), 1);
  assert.deepEqual(started, []);
  assert.match(output(), /control\.lua.*2/);
  assert.equal(errors(), "Error: Factorio was not started, because the require above would crash it");
});

const LOGIN = "/home/me/login/player-data.json";
// [system, name and release, FACTORIO_PATH, command, --factorio-path, PATH, linked login]
const RUNS = [
  ["Windows", WINDOWS, "C:/factorio.exe", process.execPath, "C:/factorio.exe", "/bin", []],
  ["WSL with the Factorio of Windows", WSL, "/mnt/c/factorio.exe", "node.exe", "C:\\factorio.exe", "/bin:/mnt/c/Program Files/nodejs", []],
  ["WSL with the Factorio of Linux", WSL, FACTORIO, process.execPath, FACTORIO, "/bin", [LOGIN]],
  ["Linux", LINUX, FACTORIO, process.execPath, FACTORIO, "/bin", [LOGIN]],
  // Nothing converts a path outside of WSL, whatever the name of the file is.
  ["Linux with an .exe", LINUX, "/mnt/c/factorio.exe", process.execPath, "/mnt/c/factorio.exe", "/bin", [LOGIN]],
  ["Windows with a release that names Microsoft", { ...WSL, platform: "win32" }, "/mnt/c/factorio.exe", process.execPath, "/mnt/c/factorio.exe", "/bin", []],
];

for (const [name, system, factorio, command, factorioPath, searchPath, logins] of RUNS) {
  test(`a run on ${name} starts the right Node, and links the Factorio login only for a Factorio of Linux`, (t) => {
    const env = { PATH: "/bin", FACTORIO_PATH: factorio, FACTORIO_PLAYER_DATA: LOGIN };
    const { start, started, linked } = setUp(t, { system, env });
    assert.equal(start(), 0);
    assert.deepEqual([started[0].command, started[0].args], [command, [CLI, "run", "--factorio-path", factorioPath]]);
    assert.equal(started[0].options.env.PATH, searchPath);
    assert.deepEqual(linked, logins);
  });
}

test("without FACTORIO_PLAYER_DATA no login is linked", (t) => {
  const { start, linked } = setUp(t);
  start();
  assert.deepEqual(linked, []);
});

test("the Factorio login replaces an old one in the folder where factorio-test-cli looks for it", (t) => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "home-"));
  t.after(() => fs.rmSync(home, { recursive: true }));
  const source = path.join(home, "login.json");
  const link = path.join(home, ".factorio", "player-data.json");
  fs.writeFileSync(source, "my login");

  // On Windows, only some users may create a symbolic link, so a copy stands in for it. Like the link, it fails when the file exists.
  const copy = (from, to) => fs.copyFileSync(from, to, fs.constants.COPYFILE_EXCL);
  linkPlayerData(source, home, copy);
  assert.equal(fs.readFileSync(link, "utf8"), "my login");
  fs.writeFileSync(source, "my new login");
  linkPlayerData(source, home, copy);
  assert.equal(fs.readFileSync(link, "utf8"), "my new login");
});

test("a missing Factorio login is an error that names the file", () => {
  assert.throws(() => linkPlayerData("/missing/login.json", "/missing/home", assert.fail), /^Error: FACTORIO_PLAYER_DATA does not exist: \/missing\/login\.json$/);
});
