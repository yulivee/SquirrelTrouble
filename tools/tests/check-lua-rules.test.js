const test = require("node:test");
const assert = require("node:assert/strict");
const { checkRules } = require("../../scripts/check-lua-rules.js");

const STORAGE = `
function storage_lib.ensure()
  storage.squirrels = storage.squirrels or {}
  storage.old_panels = nil
end`;

const linesOf = (file, source) =>
  checkRules({ "scripts/storage.lua": STORAGE, [file]: source }).map(({ line, message }) => `${line} ${message}`);

// [rule, file, bad code, line and start of the message, good code]
const RULES = [
  ["require inside a function", "scripts/a.lua",
    'local function f()\n  return require("scripts.b")\nend', /^2 Move this require/,
    'local b = require("scripts.b")\nlocal function f()\n  return b\nend'],
  ["local copy of a module field", "scripts/a.lua",
    'local b = require("scripts.b")\nlocal run = b.run', /^2 Use the field through its module/,
    'local b = require("scripts.b")\nlocal result, half = b.run(), b.size / 2'],
  ["local copy of a deps field", "scripts/a.lua",
    "function M.install(deps)\n  local run = deps.run\nend", /^2 Use the field through its module/,
    "function M.install(deps)\n  deps.run()\nend"],
  ["local copy of an installed function", "scripts/a.lua",
    'local ops = require("scripts.b").install({})\nlocal run = ops.run', /^2 Use the field through its module/,
    'local ops = require("scripts.b").install({})\nops.run()'],
  ["event registered outside runtime.lua", "scripts/a.lua",
    "script.on_nth_tick(60, f)", /^1 Register the event in scripts\/runtime\.lua/,
    "script.on_init(f)"],
  ["storage key without a default", "scripts/a.lua",
    "local function f()\n  return storage.squirels\nend", /^2 Give storage\.squirels a default value/,
    "local function f()\n  return storage.squirrels\nend"],
  ["pairs over get_contents()", "scripts/a.lua",
    "for name, count in pairs(inventory.get_contents()) do end", /^1 Use ipairs/,
    "for _, item in ipairs(inventory.get_contents()) do end"],
  ["pairs over a local with get_contents()", "scripts/a.lua",
    "local items = inventory.get_contents()\nfor name in pairs(items) do end", /^2 Use ipairs/,
    "local items = inventory.get_contents()\nitems = {}\nfor _, item in ipairs(items) do end"],
  ["write to active", "scripts/a.lua",
    "entity.active = false", /^1 Write disabled_by_script/,
    "entity.disabled_by_script = true\nlocal is_active = entity.active"],
  ["spill_item_stack without allow_belts", "scripts/a.lua",
    "surface.spill_item_stack({position = p, stack = s})", /^1 Set allow_belts/,
    "surface.spill_item_stack({position = p, stack = s, allow_belts = false})\nsurface.spill_item_stack(options)"],
  ["game while a test file loads", "tests/a_test.lua",
    'describe("a", function()\n  local tick = game.tick\nend)', /^2 Move this into it\(\)/,
    'describe("a", function()\n  it("b", function()\n    return game.tick\n  end)\nend)'],
  ["storage in a nested describe", "tests/a_test.lua",
    'describe("a", function()\n  describe.skip("b", function()\n    storage.squirrels = {}\n  end)\nend)', /^3 Move this into it\(\)/,
    'describe("a", function()\n  before_each(function()\n    storage.squirrels = {}\n  end)\nend)'],
  ["syntax of Lua 5.3", "scripts/a.lua",
    "local x = 1\nlocal half = x // 2", /^2 .*Factorio runs Lua 5\.2/,
    "local x = 1\nlocal half = math.floor(x / 2)"],
  ["lookup by unit number", "scripts/a.lua",
    "local function f()\n  return game.get_entity_by_unit_number(1)\nend", /^2 Store the LuaEntity itself/,
    "local function f(record)\n  return record.entity\nend"],
];

for (const [rule, file, bad, finding, good] of RULES) {
  test(`reports: ${rule}`, () => {
    const lines = linesOf(file, bad);
    assert.equal(lines.length, 1, lines.join("\n"));
    assert.match(lines[0], finding);
    assert.deepEqual(linesOf(file, good), []);
  });
}

test("allows events in runtime.lua", () => {
  assert.deepEqual(linesOf("scripts/runtime.lua", "script.on_event(defines.events.on_tick, f)"), []);
});

test("allows a local that starts with a module field and changes later", () => {
  assert.deepEqual(linesOf("scripts/a.lua", 'local b = require("scripts.b")\nlocal base = b.base\nif x then base = b.other end'), []);
});

test("does not take a local for the module of the same name", () => {
  assert.deepEqual(linesOf("scripts/a.lua", 'local b = require("scripts.b")\nlocal function f(b)\n  local x = b.x\nend'), []);
});

test("allows local copies in tests", () => {
  assert.deepEqual(linesOf("tests/a_test.lua", 'local b = require("scripts.b")\nlocal run = b.run'), []);
});

test("allows a removed storage key only where old saves are handled", () => {
  const use = "local function f()\n  return storage.old_panels\nend";
  assert.deepEqual(linesOf("tests/storage_test.lua", use), []);
  assert.deepEqual(linesOf("migrations/a.lua", use), []);
  assert.equal(linesOf("scripts/a.lua", use).length, 1);
});
