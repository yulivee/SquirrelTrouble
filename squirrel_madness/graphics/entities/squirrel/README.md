# Squirrel sprite sources

Only the consolidated sheets in this directory are loaded by the mod:

- `sq.png` / `sq_shadow.png` — matching body and shadow sheets with 132×78 frames
- `sq_belt_theft.png` / `sq_belt_theft_shadow.png` — matching 528×234 sheets for the belt theft poses
- `sq_dead.png` / `sq_dead_shadow.png` — corpse animation (137×78 and 119×74, single frame)

`squirrel.png` previews the combined body and shadow layers. The game loads the
matching icon from `graphics/icons/squirrel.png`.

The combined sheets use eight columns. The first ten rows contain five run frames
for each of the 16 directions. The next two rows start at y = 780 and contain one
sitting frame per direction. Both animations start north and proceed
clockwise. `sq_sit.png` holds the eight main sitting directions as a separate
preview.

The belt theft sheets use the same frame size. Each row is one pose in the
order crouch, reach, and hold. The four columns face north, east, south, and
west to match the belt. Idle squirrels and belt inspections use the sitting pose.

The historical Paint.NET source `squirrel.pdn` and the export directories are
from the earlier squirrel artwork:

- `rotations/` — 8 single-frame directional poses
- `run/<direction>/frame_00N.png` — 48 loose run frames (8 directions × 6 frames)
- `run-strips/` — 8 per-direction horizontal strips

The current running, sitting, and corpse artwork was generated using the same
sitting squirrel design as a reference. The shadow layers were projected from
the new silhouettes and packed in the same frame order as the bodies.
