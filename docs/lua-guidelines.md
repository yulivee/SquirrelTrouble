# Factorio Lua Rules — squirrel_madness

Rules for Factorio 2.1 Lua in this mod that no tool checks. Many of these mistakes raise no error when the mod loads: they lose data silently, or crash only when the code runs.

`npm run lint:lua` and `npm run check:types` check the other rules, and each finding says what is wrong. The reasons for our own checks are in [check-lua-rules.js](../scripts/check-lua-rules.js).

## Module packages

- A package lives at `scripts/<name>/`. Its entry point and hub is `module.lua`, and other packages require only this file, for example `require("scripts.regions.module")`. Keep the tick loop in the hub.
- Split a module by cohesive subsystem. Extract the part with the fewest callers first, and plan the direction of the requires before you start.
- A submodule requires only modules that do not lead back to it, for example `constants`, `storage` or `scripts.regions.module`. A leaf such as `render` or `stash` is a plain table without `install`.
- When a submodule needs functions of the hub or of a sibling, break the cycle: move the function to its caller or to a third module, or write `function M.install(deps) ... return {...} end`. The hub then passes the functions in and keeps the result in one local: `local population_ops = population_module.install({...})`.
- Reach every function and constant through its module, also as a value: `update_each_squirrel(decisions.update_squirrel, tick)`. Code outside of functions reads the field while the file loads, so the field must already have its value there. Otherwise the value is `nil`, and no error appears until the call.
- When you move a function, let its callers use the new module directly, and delete a `local X` declaration that only existed for it.
- Test a submodule with `install` by passing controllable stubs, and run its logic against real prototypes, entities, inventories, and `storage`.

## Events

- Prefer event-driven bookkeeping and scheduled region updates over broad scans on every tick.
- Register each event, custom input and `on_nth_tick` interval once in `scripts/runtime.lua`. A second registration silently replaces the first one, even with different filters.
- A registered handler is a dispatcher: it validates the event, filters by entity, input or context, and calls the subsystem. Extend the existing dispatcher for a new reaction.
- Extend the event filter too. `on_entity_damaged` fires only for the squirrel entities, so a reaction to damage on any other entity never runs until that entity is in the filter.

## Storage

- `ensure()` in `scripts/storage.lua` gives each key its default value: `storage.key = storage.key or default`. `on_init`, `on_configuration_changed`, and the periodic refresh call it. When you remove a key, set it to `nil` there, so that old saves drop it.
- `on_load` may only read `storage`, and `game` does not exist there. Use it for one thing: to register an event handler again that was registered under a condition. A player who joins a multiplayer game runs only `control.lua` and `on_load`, so a missing registration causes a desync.
- Store the `LuaEntity` itself, not its unit number: the game cannot find most entities by it.
- Before you change the shape of stored data, read [old-saves.md](old-saves.md).

## Entities, players and surfaces

- `surface.create_entity` ignores collisions and can place an entity on top of another. Call `surface.can_place_entity` first.
- `entity.destroy()` raises no event. Do the cleanup yourself, or pass `{raise_destroy = true}` so that this mod and other mods receive `script_raised_destroy`.
- In remote view, `player.position` and `player.surface` are those of the map view. For the engineer, use `player.physical_position` and `player.physical_surface`.
- To keep something active around players, use `scripts/util/player_places.lua`. It returns the place of the engineer and, in remote view, also the map view.
- For the other end of an underground belt, read `underground_belt_neighbour`. `belt_neighbours` does not contain that end.
- `surface.request_to_generate_chunks(position, radius)` and then `surface.force_generate_chunk_requests()` generate chunks at once, also in `on_init`.
- The inventories of crafting machines and labs are in [prototype-guidelines.md](prototype-guidelines.md#crafting-machines).

## Localised strings

A localised string takes at most **20 parameters**, without the key. For more, nest tables: each one counts as one parameter, up to 20 levels deep.

## Looking up the API

Before you call an API that the mod does not call yet, or one that the changelog lists as changed, look it up in this order. [api-online.md](api-online.md) has the addresses for a machine without Factorio, and links that also help with one: what Factorio adds to Lua, the names of all base game prototypes, and other mods.

1. Context7, to find the API and what it does: `ctx7 docs /websites/lua-api_factorio_stable "<query>"`. Its snippets are partly rewritten summaries, so exact types and signatures can be wrong.
2. The local HTML docs, for exact types and signatures. They always match the installed version: `C:/Program Files/Factorio/doc-html/` (WSL: `/mnt/c/Program Files/Factorio/doc-html/`), e.g. `classes/LuaEntity.html`.
3. The local changelog, sections `Scripting` and `Modding`, to find what changed between versions: `C:/Program Files/Factorio/data/changelog.txt`.
4. The local base game code, for a working example of a prototype: `C:/Program Files/Factorio/data/base/prototypes/`.

## Types

- Fix the cause of a finding, usually with a type annotation. Turn a finding off only on its own line, with the reason in a comment, and never `undefined-field`: it finds misspelled field names. When a finding makes no sense, read [emmylua-quirks.md](emmylua-quirks.md).
- In `scripts/` and `prototypes/`, annotate every function with `---@param` and `---@return`. The type check does not see a missing annotation of a function that is a table field or has no parameters. A callback inside a call, such as the comparator of `table.sort`, gets its types from the call.
- Describe a table that is stored or passed between functions as a `---@class`, next to the code that creates it, and use it for every parameter that takes the table, for example `RegionReport`. An untyped value is `any`, and no check sees a misspelled field of it. Do not write `any` to get around a finding.
- EmmyLua does not find a misspelled field behind an optional field without a check for `nil` first: `record.target.item_namee` passes, but after `if record.target then` it is a finding.
- Use `MapPosition` for a position that a function takes, and `MapPosition.struct` for one that it stores or returns: only this one promises `x` and `y`. For an area with such corners, return `Area` from `scripts/util/position.lua`.

## FactorioTest

- A `describe` body runs at load time. A helper that it calls must not use `game` or `storage` either, and the check does not see this case.
- Destroy in `after_each` what `before_each` created, and reset the `storage` keys that the test uses. FactorioTest resets neither.
- For behavior over several ticks, call `async(timeout_ticks)`, then `after_ticks(n, fn)` or `on_tick(fn)`, and `done()` at the end.

## Mod compatibility

- Guard Space Age content with `mods["space-age"]` in the data stage and `script.active_mods["space-age"]` at runtime.
- Guard changes to prototypes of optional dependencies as described in [prototype-guidelines.md](prototype-guidelines.md#data-stage).
- Before a remote call, check `remote.interfaces["ModName"] and remote.interfaces["ModName"]["function_name"]`.
