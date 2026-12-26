# Entity Checklist — squirrel_madness

Read only the cases that your change touches, and answer each question with a runtime test. You are done when every question of your cases has a test, or a line in the pull request that says why it does not apply.

The mod does not handle the events marked with ✗. Note in the pull request what that means for your entity, but do not widen the change.

## Players can place it

- Does each way to build it create the record? Events: `on_built_entity`, `on_robot_built_entity`, `script_raised_built`, `script_raised_revive`, `on_space_platform_built_entity` ✗, `on_entity_cloned` ✗.
- Does it keep its quality from item to entity and back?
- Do the pipette, undo after mining, and the ghost after destruction work?
- Does a blueprint contain it, with its wires, also to neighbors that are still ghosts?
- Does an upgrade by robots keep its contents and leave exactly one record?

When **several prototypes share one item**, like the empty and the filled feeder, the item places only one of them. Ask for each other prototype:

- Does `placeable_by` name the item? Without it, blueprints leave the entity out, no ghost appears, undo and the pipette fail, and the game refuses upgrade orders.
- Does mining give the shared item?
- Does a copy from a blueprint or ghost end up with the right variant and exactly one record? It starts as the variant of the original, but without its items.
- What if a blueprint lies over the other variant? Normal building refuses the whole blueprint, forced building skips the entity, and superforced building replaces it.

## Code replaces it with another entity

Create the new entity before you destroy the old one, so that everything can move over directly, as `replace_variant` in `scripts/feeders/module.lua` does. Test both directions. Does the new entity keep:

- quality? Without `quality`, `create_entity` uses normal, and items may no longer fit.
- health, direction, and force?
- items with their data, such as damage and ammo? Move each slot with `swap_stack`.
- slot limit and circuit settings? `copy_settings` copies both.
- circuit wires in both colors, also to a neighbor that is replaced next?
- `last_user`, and the deconstruction or upgrade order? Give the order again with `last_user` as its player, or undo cannot cancel it. An upgrade order must name the new variant.
- the ghost of a superforced blueprint on it? Set `preserve_ghosts_and_corpses`.
- its item request? `proxy_target` is read-only, so create a new request and destroy the old one. Robots on their way must still bring exactly the requested items.
- the open window? Set `player.opened` to the new entity.
- the inserters that fill or empty it?

The old entity goes away without an event. Does anything still point to it: record, indexes, targets, selections, drawings, or an entry of the kinds under [It is removed or disappears, or you store data about it](#it-is-removed-or-disappears-or-you-store-data-about-it)?

## Code moves it, also to another surface

- Does old state go away: fear, target, goal, ride?
- Does it change from the index of the old region to that of the new one?
- What if another mod moves it? Event: `script_raised_teleported` ✗.
- Squirrels only: does it stay when no player is near? `remove_distant_squirrels` skips only records with `relocated`.

## It is removed or disappears, or you store data about it

- Does each way clean up? Events: `on_player_mined_entity`, `on_robot_mined_entity`, `on_entity_died`, `script_raised_destroy`, `on_space_platform_mined_entity` ✗.
- What cleans up when it vanishes without an event, through another mod, a command, or a deleted chunk?
- Does its loot land somewhere? On a surface without chunks, `spill_item_stack` without `max_radius` freezes the game.
- Is its data gone when its surface is deleted or cleared? A new surface can get the same index. Add each new table with a surface index to `scripts/surface_data.lua`; nothing reports a forgotten one.
- Does every entry about it go away, also far from all players: cooldowns, counters, event lists? Store the entity, and also its unit number if a table uses it as a key.
