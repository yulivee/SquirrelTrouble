# Asset Requirements — squirrel_madness

What new graphics must look like technically, which ones are missing, and what we may reuse. For the visual style, see [factorio-art-style-reference.md](factorio-art-style-reference.md).

## Format

- Use PNG files with transparency, in `squirrel_madness/graphics/`: `icons/`, `technology/`, or `entities/<group>/`.
- Icons of items and entities are 64x64 pixels. Technology icons are 256x256 pixels.
- Draw world sprites at 64 pixels per tile and set `scale = 0.5` in the prototype.
- Feeders and the forest stash cover 1x1 tile. The forest survey station covers 3x3 tiles, because it is a copy of the radar.
- When a sprite has other dimensions than the one it replaces, change the size, shift, and frame fields in the prototype too.
- A radar shows its pictures by rotation. To animate one, use each frame as one direction, as `create_survey_station` in `prototypes/entities.lua` does.
- The squirrel sheets and their sources are described in [the squirrel graphics README](../squirrel_madness/graphics/entities/squirrel/README.md).

## Missing graphics

These still use base game graphics:

- icons: nut sapling, nut tree, harvested nut tree, forest stash
- world sprites: nut sapling, harvested nut tree
- technology icons: all five

To find the current list, search the prototypes: `grep -rn '__base__/graphics' squirrel_madness/prototypes`. World sprites do not show up there, because copied prototypes keep the base game sprites.

Planned features need more graphics. Their issues are under the epic [#44](https://github.com/yulivee/SquirrelTrouble/issues/44):

- nut harvester ([#46](https://github.com/yulivee/SquirrelTrouble/issues/46)): icon and world sprite
- tree healing ([#47](https://github.com/yulivee/SquirrelTrouble/issues/47)): icon for the healing item

## Reuse and licenses

Before you add graphics or sounds from someone else, check that the license allows redistribution in a public mod. Then add the author, source, and license to [THIRD_PARTY.md](../squirrel_madness/THIRD_PARTY.md).

| Source | License | Use |
| --- | --- | --- |
| [Krastorio 2 Assets](https://mods.factorio.com/mod/Krastorio2Assets) | GNU LGPLv3 | Allowed. Look here first for building graphics. |
| [Hurricane046](https://mods.factorio.com/user/Hurricane046) | CC BY | Allowed with credit. The forest survey station comes from here. |
| [Free graphics for modders](https://github.com/snouz/factorio_free_graphics_for_modders) | see each entry | Check the license of the single asset. |
| Space Exploration, Alien Biomes | Limited Distribution Only | Do not copy. |
| T-Re(e)plant | No Public Derivatives | Do not copy graphics or code. |
| Unity Asset Store | standard store license | Do not use without written permission to redistribute rendered sprites. |

Robot Tree Farm update (CC BY-SA 4.0) is an optional dependency, and Arborist (MIT) is planned as one ([#47](https://github.com/yulivee/SquirrelTrouble/issues/47)). The mod works with them but contains nothing of theirs. If you copy code from Arborist, include its copyright and permission notice. Do not copy from Robot Tree Farm, because its license would then apply to the result.

The mod portal showed these licenses on 2026-12-23, except those of Hurricane046, the free graphics, and Unity.
