# Factorio Prototype Rules — squirrel_madness

Rules for prototypes, recipes, crafting machines, and technologies. Nearly all of these mistakes fail silently: the mod loads, but the feature does nothing.

## Data stage

- Factorio ignores unknown prototype fields, so a misspelled field does nothing. After a prototype change, let Factorio list the unused fields:
  `factorio --mod-directory <folder with the mod> --check-unused-prototype-data --create <new save file>`
  Each unused field gives a line such as `Value ROOT.recipe.nut-feeder.enabeld was not used.` A line about a prototype you changed must be gone before you finish.
- `data.raw` contains only what is loaded so far. In `data.lua`, a check for another mod's prototype misses everything that mod adds in `data-updates.lua` or `data-final-fixes.lua`. Run the check in a later stage, and list the mod as an optional dependency (`? mod-name`) so that it loads first.
- `data.raw["some-type"]` can be `nil` if no prototype of that type has been registered yet. Always guard with `data.raw["some-type"] and data.raw["some-type"]["name"]` before indexing.
- `data.raw.item` does not contain all items. Tools, ammo, capsules, modules, armor, and guns have their own types.
- A renamed prototype needs a JSON file in `migrations/`. Without it, placed entities and stored references are lost. After a rename, an entity keeps its unit number and stored references stay valid. After a change of its `type`, they do not.

## Entities

- `hidden` is a standalone boolean field on a prototype table, **not** an entity flag string. Set it as `hidden = true` at the top level of the prototype.
- `collision_mask = {layers = {}}` — an empty `layers` table makes an entity non-collidable with everything.
- `energy_source = {type = "void"}` — entity consumes no power and needs no electric network.
- `entity.destructible = false` prevents the entity from taking damage, but `entity.destroy()` in script still works.
- `circuit_wire_max_distance` is 0 by default, so nobody can connect a circuit wire to the entity.
- An inserter needs `allow_custom_vectors = true` before a script can move its pickup or drop position. Without it, writing the position does nothing.
- A copy made with `table.deepcopy` keeps `next_upgrade` and `fast_replaceable_group`. The upgrade planner then turns your machine into the vanilla one. Set or clear both.

## Recipes

- Set the recipe category with `categories`, a list. Factorio 2.1 replaced the old field `category`.
- A category of its own already keeps a recipe out of hand crafting, because the character crafts only `crafting` and `hand-crafting`. `hide_from_player_crafting` matters only for those two.
- Results with a chance use `independent_probability` or `shared_probability`. With `independent_probability`, each result has its own roll, so a craft can give all of them or none. For "either A or B", give the results `shared_probability` ranges that do not overlap.
- Productivity modules work only if the recipe sets `allow_productivity = true` (the default is `false`) and the machine allows the effect.
- An ingredient that the recipe gives back needs `ignored_by_productivity`, or productivity multiplies it.
- A recipe with one product takes the name of that product. Give a second recipe for the same product its own `localised_name`.

## Crafting machines

- `allowed_effects` limits beacons as well as modules. By default, no effect is allowed.
- A copy of `assembling-machine-1` ignores modules and beacons, even if you add module slots, because it inherits `effect_receiver`. Copy `assembling-machine-2`, or replace `effect_receiver`.
- A machine without a recipe has no usable output slot: inserting into it returns 0. With a recipe set, a script can insert the product of that recipe, and nothing else.
- Inventories: `defines.inventory.crafter_input`, `crafter_output`, and `crafter_trash`, and `lab_input` for labs. Read them with `entity.get_inventory(...)`.
- `entity.set_recipe(recipe)` empties the input slots and returns the removed items as `ItemWithQualityCount[]`. The list includes the ingredients of a craft in progress. It also includes items that the new recipe could use. Always store or spill the returned items, or they are lost.
- `entity.crafting_progress > 0` means that the ingredients of the current craft are no longer in the input slots.
- To stop a machine from a script, set `disabled_by_script = true`. Set `custom_status` as well, so that the player sees the reason.

## Technologies

- A name that ends in `-<number>` is a level. The locale key leaves out the number, and the levels must have no gaps.
