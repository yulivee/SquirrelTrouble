# Squirrel sprite sources

Only the consolidated sheets in this directory are loaded by the mod:

- `sq.png` / `sq_shadow.png` — run and belt-sitting animation (132×78, 16 directions, assembled as `stripes`)
- `sq_dead.png` / `sq_dead_shadow.png` — corpse animation (137×78 and 119×74, single frame)
- `squirrel.png` — icon source
- `squirrel.pdn` — editable Paint.NET source

The remaining directories are the intermediate export stage the sheets were assembled from, kept
so the sheets can be rebuilt without regenerating the artwork:

- `rotations/` — 8 single-frame directional poses
- `run/<direction>/frame_00N.png` — 48 loose run frames (8 directions × 6 frames)
- `run-strips/` — 8 per-direction horizontal strips

Nothing in `prototypes/` references these directories. There is currently no tooling that rebuilds
`sq.png` from them; the assembly was done by hand. If you regenerate the sheets, update this note.
