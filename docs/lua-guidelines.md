---
path: squirrel_madness/**/*.lua
---

# Factorio Lua Rules — squirrel_madness

These rules capture hard-won lessons from working with the Factorio 2.1 Lua API. Follow them exactly; violating them causes silent data loss or crashes that are difficult to debug.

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
- Split a module by cohesive subsystem, ordering extractions by inbound coupling (smallest, least-depended-on first). Keep the most entangled core (state machine, tick loop) in `module.lua`.
- Dependency direction (see the `require()` rules above):
  - A submodule may directly `require` only leaf modules it does not cycle with (e.g. `constants`, `scripts.<pkg>.position`, `scripts.<pkg>.storage`, `scripts.regions.module`). Never directly require a sibling subsystem you also call back into.
  - When a subsystem needs functions from the hub or from a sibling subsystem, expose `function M.install(deps) ... return { ... } end` and let `module.lua` inject the callbacks and assign the returned functions to locals. This is the established pattern (`flee`, `targeting`, `carrying`).
  - Pure leaf submodules with no hub dependencies (e.g. `render`, `position`, `storage`, `stash`, `belt`) are plain tables required directly — no `install`.
- Preserve forward-declared-local upvalues when extracting. Leave the `local X` declaration and its assignment site in place; only swap the inline body for `X = ops.X`. Moving a declaration below a closure that captures it produces a nil upvalue that no grep or parse check will catch.
- Test submodules behaviorally at runtime: if the submodule has an `install`, call it with controllable stubs, and exercise the real logic against real prototypes, entities, inventories, and `storage`.
- Every extraction must keep the full suite green, checked by the total passed count (see `## Testing` in [AGENTS.md](../AGENTS.md)).

## Runtime event registration

- Prefer event-driven bookkeeping and scheduled region updates over broad scans on every tick.
- Register each Factorio event or custom input only once, from `control.lua` or the central runtime registration function in `scripts/runtime.lua`. A second `script.on_event` for the same event silently replaces the first handler, even with different filters. Treat `script.on_nth_tick` with the same interval the same way.
- Treat the registered handler as a dispatcher: validate the event payload, filter by entity name/type/input/context, and then call the relevant subsystem function.
- Do not register the same event independently from feature modules such as `scripts/squirrels/`, `scripts/habitat/`, `scripts/feeders/`, or `scripts/regions/`.
- When adding a subsystem reaction to an existing event, extend the existing dispatcher. If its registration has an event filter, extend the filter too: `on_entity_damaged` only fires for the squirrel entities, so a reaction to damage on any other entity never runs until that entity is in the filter.

## Storage / global state

- Use `storage.*` for all persistent runtime state. `global` was renamed to `storage` in Factorio 2.0 — never write `global`.
- Always initialise storage keys in `on_init` and guard in `on_configuration_changed` with `storage.key = storage.key or default`.

## Inventories

- `LuaInventory.get_contents()` returns `ItemCountWithQuality[]` (an array of objects), **not** `{[name] = count}`. Always iterate and read `.name` and `.count` from each element.
- `entity.get_inventory(defines.inventory.crafter_input)` — assembler input slot.
- `entity.get_inventory(defines.inventory.crafter_output)` — assembler output slot.
- `entity.get_inventory(defines.inventory.crafter_trash)` — assembler trash slot.
- `entity.get_inventory(defines.inventory.lab_input)` — lab input slot.

## Assembler / set_recipe behaviour

- `set_recipe` **silently deletes** any input items that do not match the new recipe's ingredients. You must move them out (to trash) before calling `set_recipe`.
- `set_recipe` **returns** in-progress items to input — but only items that exist in the new recipe. Items mid-craft that are not in the new recipe are lost unless rescued first.
- `entity.crafting_progress > 0` means ingredients have already been consumed from input and are "inside" the craft.

## Prototypes

- `hidden` is a standalone boolean field on a prototype table, **not** an entity flag string. Set it as `hidden = true` at the top level of the prototype.
- `collision_mask = {layers = {}}` — an empty `layers` table makes an entity non-collidable with everything.
- `energy_source = {type = "void"}` — entity consumes no power and needs no electric network.
- `entity.destructible = false` prevents the entity from taking damage, but `entity.destroy()` in script still works.
- `data.raw["some-type"]` can be `nil` if no prototype of that type has been registered yet. Always guard with `data.raw["some-type"] and data.raw["some-type"]["name"]` before indexing.

## Looking up the API

Use these sources in this order:

1. Context7, to find the API and what it does: `ctx7 docs /websites/lua-api_factorio_stable "<query>"`. Its snippets are partly rewritten summaries, so exact types and signatures can be wrong.
2. The local HTML docs, for exact types and signatures. They always match the installed version: `C:/Program Files/Factorio/doc-html/` (WSL: `/mnt/c/Program Files/Factorio/doc-html/`), e.g. `classes/LuaEntity.html`.
3. The local changelog, to find what changed between Factorio versions: `C:/Program Files/Factorio/data/changelog.txt`.

## Factorio 2.1 API changes

The full list is in the `Scripting` and `Modding` sections of `data/changelog.txt` in the Factorio install. These are the ones this mod has hit:

- `LuaEntity::active` is read-only. To freeze an entity, write `entity.disabled_by_script = true`; write `false` to release it.
- `LuaPlayer::add_pin()` returns a `LuaPin`, not a chart tag. A `LuaPin` has `index` and `destroy()`, but no `tag_number`. Chart tags from `LuaForce::add_chart_tag()` still have `tag_number`.

## Localised strings

- Localised string tables (arrays starting with a translation key) have a **20-parameter limit** in Factorio. If you need more substitutions, split into nested sub-tables — each sub-table counts as one parameter to the outer table.
- Keep chunks to ≤9 entries per sub-table to leave room for the key itself.

## Surface / world

- `surface.spill_item_stack(pos, stack, enable_looted, force, allow_belts)` — pass `false` as the fifth argument to prevent items landing on belts.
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
- Guard optional-dependency prototype patches with `data.raw["type"] and data.raw["type"]["name"]` before modifying.
- Guard remote interface calls with `remote.interfaces["ModName"] and remote.interfaces["ModName"]["function_name"]` before calling.
