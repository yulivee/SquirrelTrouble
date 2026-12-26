# Factorio Lua Rules — squirrel_madness

Rules for Factorio 2.1 Lua in this mod. Many of these mistakes raise no error when the mod loads: they lose data silently, or crash only when the code runs.

Factorio runs Lua 5.2 with [its own additions](https://lua-api.factorio.com/latest/auxiliary/libraries.html). Syntax from Lua 5.3 and later, such as `//` and bitwise operators, does not load.

## Runtime vs Data stage

- `data:extend({...})` is data-stage only — never call it from `control.lua` or any script it requires.
- `storage.*` is runtime-only — never reference it during data stage.
- `script.*`, `game.*`, `remote.*` are runtime-only — do not use in `data*.lua` or `settings*.lua`.

## `require()` is parse-time only

- `require()` may only be called while `control.lua` (and its transitive requires) is being parsed. Calling it inside any function body that runs later — event handlers, remote interface methods, tick callbacks — crashes with `Require can't be used outside of control.lua parsing.` on first invocation.
- All `require()` calls in every module must therefore be at the top of the file, before any function definitions. No lazy/inline requires.
- This rules out the usual lazy-require workaround for circular dependencies between sibling modules. If sub-module A needs B and B needs A, the cycle must be broken structurally: move the called function into the caller's module, hoist the shared logic into a third module, or pass dependencies in via an `install(deps)` / setter pattern called from `control.lua` parse time.
- When extracting a new sub-module from `scripts/runtime.lua` or another module, plan the dependency direction up front so all requires can stay top-level.

## Module packages

Large runtime modules are organized as package directories rather than single files. Follow these conventions when growing or splitting a module.

- A package lives at `scripts/<name>/` with `module.lua` as the entry point and hub. Consumers require the package via `scripts.<name>.module` (for example `require("scripts.regions.module")`). The canonical entry is always `<name>/module.lua`.
- Split a module by cohesive subsystem, ordering extractions by inbound coupling (smallest, least-depended-on first). Keep the tick loop in `module.lua`.
- Dependency direction (see the `require()` rules above):
  - A submodule may directly `require` only leaf modules it does not cycle with (e.g. `constants`, `scripts.<pkg>.position`, `scripts.<pkg>.storage`, `scripts.regions.module`). Never directly require a sibling subsystem you also call back into.
  - When a subsystem needs functions from the hub or from a sibling subsystem, expose `function M.install(deps) ... return { ... } end` and let `module.lua` inject the callbacks and keep the returned table in one local, for example `local population_ops = population_module.install({...})`. This is the established pattern (`population`, `view`, `debug`).
  - Pure leaf submodules with no hub dependencies (e.g. `render`, `position`, `storage`, `stash`, `belt`, `carrying`, `flee`) are plain tables required directly — no `install`.
- In `scripts/`, call a function through its module: `record_ops.create_record(...)`, not a local copy such as `local create_record = record_ops.create_record`. The call then shows which file the function comes from, and a search for its name finds every use.
  - The same applies to functions from `install`: call `deps.remove_record(...)` in the submodule and `population_ops.active_region_coords()` in `module.lua`.
  - Read constants and other module fields the same way: `constants.chunk_size` at each use, without a local name for it. A local for a computed value is fine.
  - Pass a function as a value through its module too, for example `update_each_squirrel(decisions.update_squirrel, tick)`. Code outside of functions reads the field while the file loads, so the field must already have its value there. Otherwise the value is `nil`, and no error appears until the call.
  - Do not name a parameter or a local like a required module. It hides the module in that scope.
- When you move a function to another file, replace its callers with calls through the new module, and delete a `local X` declaration that only existed for the moved function. Keep the declaration of a local function above every function that uses it: below them, the name is a global with the value `nil`.
- Test submodules behaviorally at runtime: if the submodule has an `install`, call it with controllable stubs, and exercise the real logic against real prototypes, entities, inventories, and `storage`.
- Every extraction must keep the full suite green, checked by the total passed count (see `## Testing` in [AGENTS.md](../AGENTS.md)).

## Runtime event registration

- Prefer event-driven bookkeeping and scheduled region updates over broad scans on every tick.
- Register each Factorio event or custom input only once, from `control.lua` or the central runtime registration function in `scripts/runtime.lua`. A second `script.on_event` for the same event silently replaces the first handler, even with different filters. `script.on_nth_tick` with the same interval behaves the same way.
- Treat the registered handler as a dispatcher: validate the event payload, filter by entity name/type/input/context, and then call the relevant subsystem function. Feature modules such as `scripts/squirrels/` or `scripts/feeders/` export functions and register nothing themselves.
- When adding a subsystem reaction to an existing event, extend the existing dispatcher. If its registration has an event filter, extend the filter too: `on_entity_damaged` only fires for the squirrel entities, so a reaction to damage on any other entity never runs until that entity is in the filter.

## Storage / global state

- Use `storage.*` for all persistent runtime state. `global` was renamed to `storage` in Factorio 2.0 — never write `global`.
- Add every storage key to `ensure()` in `scripts/storage.lua` with `storage.key = storage.key or default`. `on_init`, `on_configuration_changed`, and the periodic refresh all call it. When you remove a key, set it to `nil` there, so that old saves drop it.
- `on_configuration_changed` does not run when only Lua code changed. It needs a new mod or game version, or a changed mod list, startup setting or prototype set. To test changed code in that handler with an existing save, raise the version in `info.json`. When a repair must reach every existing save, add a Lua file with a new name to `migrations/` and do the repair there: the game runs it once per save. In an existing save it runs before `on_load`. In a new game, or when the mod is new in a save, it runs after `on_init`, and `on_load` does not run. Do not rely on the handler for it: a Lua migration alone does not trigger `on_configuration_changed` in 2.1.28, although the API docs say so.
- `on_load` may only read `storage`, never write it, and `game` does not exist there. Use it for one thing in this mod: to register an event handler again that was registered under a condition. A player who joins a multiplayer game runs only `control.lua` and `on_load`, so a missing registration causes a desync.
- Store the `LuaEntity` itself, not its unit number. `game.get_entity_by_unit_number` returns `nil` unless the prototype has the `get-by-unit-number` flag, and in the base game only the character has it.

## Creating and removing entities

- `surface.create_entity` ignores collisions and can place an entity on top of another. Call `surface.can_place_entity` first.
- `entity.destroy()` raises no event. Do the cleanup yourself, or pass `{raise_destroy = true}` so that this mod and other mods receive `script_raised_destroy`.

## Player position

- In remote view, `player.position` and `player.surface` are those of the map view. For the engineer, use `player.physical_position` and `player.physical_surface`.
- To keep something active around players, use `scripts/util/player_places.lua`. It returns the place of the engineer and, in remote view, also the map view.

## Inventories

- `LuaInventory.get_contents()` returns `ItemWithQualityCount[]` (an array of objects), **not** `{[name] = count}`. Always iterate and read `.name` and `.count` from each element.
- The inventories of crafting machines and labs are in [prototype-guidelines.md](prototype-guidelines.md#crafting-machines).

## Looking up the API

Before you call an API that the mod does not call yet, or one that the changelog lists as changed, look it up. Use these sources in this order:

1. Context7, to find the API and what it does: `ctx7 docs /websites/lua-api_factorio_stable "<query>"`. Its snippets are partly rewritten summaries, so exact types and signatures can be wrong.
2. The local HTML docs, for exact types and signatures. They always match the installed version: `C:/Program Files/Factorio/doc-html/` (WSL: `/mnt/c/Program Files/Factorio/doc-html/`), e.g. `classes/LuaEntity.html`.
3. The local changelog, to find what changed between Factorio versions: `C:/Program Files/Factorio/data/changelog.txt`.
4. The local base game code, for a working example of a prototype: `C:/Program Files/Factorio/data/base/prototypes/`.

Without a local Factorio install, use the same sources online. Put the Factorio version you need in place of `<version>`, for example `2.1.28`:

- API docs: `https://lua-api.factorio.com/<version>/`. The address with `latest` moves on with each release.
- Changelog and base game code: `https://raw.githubusercontent.com/wube/factorio-data/<version>/changelog.txt` and `https://github.com/wube/factorio-data/tree/<version>`

More references:

- Names of all base game prototypes: <https://wiki.factorio.com/Data.raw>
- Other mods, their versions, and their dependencies: <https://mods.factorio.com>

## Factorio 2.1 API changes

The full list is in the `Scripting` and `Modding` sections of `data/changelog.txt` in the Factorio install. These are the ones this mod has hit:

- `LuaEntity::active` is read-only. To freeze an entity, write `entity.disabled_by_script = true`; write `false` to release it.
- `LuaEntity::neighbours` is gone, and reading it crashes. For the other end of an underground belt, read `underground_belt_neighbour`. `belt_neighbours` does not contain that end.
- `LuaPlayer::add_pin()` returns a `LuaPin`, not a chart tag. A `LuaPin` has `index` and `destroy()`, but no `tag_number`. Chart tags from `LuaForce::add_chart_tag()` still have `tag_number`.

## Type check

- `npm run check:types` and the editor both use EmmyLua, and both check the scripts and the tests. A finding blocks the merge. Shared settings are in `.emmyrc.json`.
- Fix the cause of a warning, usually with a type annotation. Turn a warning off only on its own line, with the reason in a comment. Never turn off `undefined-field`, because it finds misspelled field names.
- Every function in `scripts/` and `prototypes/` needs `---@param` and `---@return`, local functions included. The rule `incomplete-signature-doc` finds missing ones, also in `tests/`, but not in a function that is a table field or an argument of a call, and not in a function without parameters. Look at these yourself in `scripts/` and `prototypes/`; in `tests/`, the findings of the rule are enough. A callback that is written inside a call, such as the comparator of `table.sort`, needs no annotation of its own, because it gets its types from the call.
- Describe a table that is stored or passed between functions as a `---@class`, next to the code that creates it. Without a type, the value is `any`, and no check sees a misspelled field. Do not write `any` to get around this.
- Give a parameter that takes a region report or a cluster report its type, `RegionReport` or `ClusterReport` from `scripts/regions/factors.lua`. Without it, no check sees a misspelled field.
- Use `MapPosition` for a position that a function takes, and `MapPosition.struct` for one that it stores or returns with `x` and `y`. Only the second one promises that `x` and `y` are there. For an area with such corners, return `Area` from `scripts/util/position.lua`.
- A function that checks an entity gets `---@return_cast entity LuaEntity` next to `---@return boolean?`. Then its caller has an entity after the check. Do not use `TypeGuard`: when the check fails, EmmyLua then takes every entity for impossible and reports the code after it.
- A test that passes only some fields of a class casts the table. In `local record = ({squirrel_id = 1}) --[[@as SquirrelRecord]]` and in an argument of a call, the parentheses are needed: without them, EmmyLua still reports the missing fields. `return {squirrel_id = 1} --[[@as SquirrelRecord]]` needs none.
- EmmyLua does not find a misspelled field behind an optional field without a check for `nil` first: `record.target.item_namee` passes, but after `if record.target then` it is a finding.
- A `local` without a value that a `before_each` fills needs a type, for example `local squirrel ---@type LuaEntity?`.

## Localised strings

- Localised string tables (arrays starting with a translation key) have a **20-parameter limit** in Factorio. The key does not count. If you need more substitutions, split into nested sub-tables: each sub-table counts as one parameter to the outer table. Tables can be nested up to 20 levels deep.

## Surface / world

- `surface.spill_item_stack` takes one table: `surface.spill_item_stack({position = position, stack = stack, allow_belts = false})`. Without `allow_belts = false`, items can land on belts.
- `surface.request_to_generate_chunks(pos, radius)` followed by `surface.force_generate_chunk_requests()` synchronously generates chunks — safe to use in `on_init`.
- Chunk position and tile position are different coordinate spaces. A chunk at `{x, y}` covers tiles `x*32` to `(x+1)*32 - 1` on each axis.

## FactorioTest

- `describe` blocks execute at **load time** — never call `game.*`, `storage.*`, or create entities inside a `describe` body. Only use them inside `it()`, `before_each`, `after_each`, etc.
- Always pair entity creation in `before_each` with `entity.destroy()` in `after_each` so tests don't leak into each other.
- Reset relevant `storage` keys in `before_each`/`after_each`; FactorioTest does not reset `storage` between tests automatically.
- For multi-tick behaviour use `async(timeoutTicks)` then `after_ticks(n, fn)` or `on_tick(fn)` inside the test body; call `done()` when finished.
- Test file location and registration: see `## Testing` in [AGENTS.md](../AGENTS.md). Register files in `scripts/tests.lua`, not in `control.lua`.

## Mod compatibility

- Always guard Space Age content with `if mods["space-age"] then … end` in data stage, or `if script.active_mods["space-age"] then … end` in runtime.
- Guard changes to prototypes of optional dependencies as described in [prototype-guidelines.md](prototype-guidelines.md#data-stage).
- Guard remote interface calls with `remote.interfaces["ModName"] and remote.interfaces["ModName"]["function_name"]` before calling.
