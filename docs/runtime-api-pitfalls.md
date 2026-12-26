# Runtime API Pitfalls — squirrel_madness

Rules for parts of the runtime API that the mod uses rarely or not yet. Most of these mistakes raise no error. General rules are in [lua-guidelines.md](lua-guidelines.md).

## Windows and messages

- Name a shortcut with `__CONTROL__<input-name>__` in the locale text. A fixed text such as "ALT+S" is wrong once the player changes the key.
- `player.opened` is not always an entity. Check `opened.object_name == "LuaEntity"` first: for an open armor it is an equipment grid, and reading its `name` or `unit_number` crashes. Test with an open armor that has a grid.
- `player.locale` is always `en` during `on_player_created`. Wait for `on_player_locale_changed`.

## Circuit networks

- `network.signals` is `nil` when there are no signals, and it shows the values of the previous tick.
- `signal.type` is `nil` for items. Read it as `signal.type or "item"`.
- `connector.connect_to(target)` returns `false` when it makes no connection, for example when the target is out of reach. Check the result.

## Unit commands

- `distraction` is `defines.distraction.by_enemy` by default, so a unit leaves its command to attack enemies. Set it explicitly when the unit must stay on its command.
