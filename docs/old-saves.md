# Changing Old Saves — squirrel_madness

How new or repaired data reaches a save that already exists.

- `on_configuration_changed` does not run when only Lua code changed. It needs a new mod or game version, or a changed mod list, startup setting or prototype set. To test changed code in that handler with an existing save, raise the version in `info.json`.
- When a repair must reach every existing save, add a Lua file with a new name to `migrations/` and do the repair there: the game runs it once per save.
- A Lua migration alone does not trigger `on_configuration_changed` in 2.1.28, although the API docs say so. Call what you need, for example `ensure()`, in the migration itself.

When a migration runs:

- In an existing save, it runs before `on_load`.
- In a new game, or when the mod is new in a save, it runs after `on_init`, and `on_load` does not run.
