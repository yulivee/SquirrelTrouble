# Entity Checklist — squirrel_madness

Read only the cases that your change touches, and answer each question with a runtime test. You are done when every question of your cases has a test, or a line in the pull request that says why it does not apply.

## Players can place it

- Does each way to build it create the record? The events are `on_built_entity`, `on_robot_built_entity`, `on_space_platform_built_entity`, `script_raised_built`, `script_raised_revive`, and `on_entity_cloned`.
- Does it keep its quality from item to entity and back?
- Do blueprints, the pipette, undo after mining, and the ghost after destruction work?

When **several prototypes share one item**, like the empty and the filled feeder, the item places only one of them. Ask for each other prototype:

- Does `placeable_by` name the item? Without it, blueprints leave the entity out, no ghost appears, undo and the pipette fail, and the game refuses upgrade orders.
- Does mining give the shared item?
- Does a copy from a blueprint or ghost end up with the right variant and exactly one record? It starts as the variant of the original, but without its items.

## Code replaces it with another entity

Create the new entity before you destroy the old one, so that everything can move over directly, as `replace_variant` in `scripts/feeders/module.lua` does. Test both directions. Does the new entity keep:

- quality? Without `quality`, `create_entity` uses normal, and items may no longer fit.
- health, direction, and force?
- items with their data, such as damage and ammo? Move each slot with `swap_stack`.
- slot limit and circuit settings? `copy_settings` copies both.
- circuit wires in both colors, also to a neighbor that is replaced next?
- `last_user`, and the deconstruction or upgrade order? Give the order again with `last_user` as its player, or undo cannot cancel it. An upgrade order must name the new variant.
- its item request? `proxy_target` is read-only, so create a new request and destroy the old one. Robots on their way must still bring exactly the requested items.
- the open window? Set `player.opened` to the new entity.
- its record and indexes in `storage`? The unit number is new.
- the inserters that fill or empty it?

## Code moves it

- Does old state go away: fear, target, goal, ride?
- Does it change from the index of the old region to that of the new one?
- Does it stay when no player is near? `remove_distant_squirrels` skips only records with `relocated`.

## It is removed or disappears

- Does each way clean up? The events are `on_player_mined_entity`, `on_robot_mined_entity`, `on_space_platform_mined_entity`, `on_entity_died`, and `script_raised_destroy`. `entity.destroy()` raises the last one only with `raise_destroy = true`.
- Does its loot land somewhere?
- What if its chunk is deleted? On a surface without chunks, `spill_item_stack` without `max_radius` freezes the game.
- What if its surface is deleted or cleared? A new surface can get the same index and then inherits the data stored under it.
- Does every entry about it go away, also far from all players? Think of cooldowns, counters, and event lists. Store the unit number, because you cannot read it from an entity that is gone.

## Code reads it from a player

- Is `player.opened` an entity? Check `object_name == "LuaEntity"`: for an open armor it is an equipment grid, and reading its `name` crashes.

## Existing saves contain it

- Does it get new fields and indexes? Nothing adds them on load, see [old-saves.md](old-saves.md).
