-- Settings for `npm run lint:lua`.
std = "lua52+factorio"
-- Factorio does not have these parts of Lua 5.2.
not_globals = {"coroutine", "io", "os"}
cache = false
max_line_length = false

stds.factorio = {
  globals = {"storage"},
  read_globals = {
    -- runtime stage
    "commands", "helpers", "prototypes", "remote", "rcon", "rendering", "script",
    -- data stage
    "data", "mods",
    -- all stages
    "defines", "localised_print", "log", "serpent", "settings", "table_size",
    table = {fields = {"deepcopy"}},
    -- Scripts write to objects below game.forces, for example technologies.
    game = {other_fields = true, fields = {forces = {read_only = false, other_fields = true}}},
  },
}

stds.factorio_test = {
  read_globals = {
    "after_all", "after_each", "after_test", "after_ticks", "async", "before_all", "before_each",
    "describe", "done", "it", "on_tick", "tags", "test", "ticks_between_tests",
    -- luassert replaces the built-in assert
    assert = {other_fields = true},
  },
}

-- The base game defines these for its own data stage code.
files["squirrel_madness/prototypes"] = {read_globals = {"grams", "util"}}

-- Each stage of Factorio lacks the globals of the other one, and using one crashes.
local runtime_only = {"commands", "game", "prototypes", "rcon", "remote", "rendering", "script", "storage"}
for _, path in ipairs({"prototypes", "data*.lua", "settings*.lua"}) do
  local stage = files["squirrel_madness/" .. path] or {}
  stage.not_globals = runtime_only
  files["squirrel_madness/" .. path] = stage
end
for _, path in ipairs({"control.lua", "migrations", "scripts", "tests"}) do
  files["squirrel_madness/" .. path] = {not_globals = {"data", "mods"}}
end

files["squirrel_madness/tests"].std = "+factorio_test"
