# Playtest Feedback Triage — 2026-07-31

Source: `Todos.txt` (playtester feedback, German). 17 items, split into bug/balance fixes vs new
features, each ordered from smallest to most extensive. Effort labels are grounded in the current
code, with file references so the estimate can be re-checked rather than trusted.

## Status

Updated as work landed. Item numbers below are this document's, not `Todos.txt` line numbers; each
section names its source item.

| # | Item | Status |
| --- | --- | --- |
| 1 | Wooden feeder behind green science | **done** `b9c7429` |
| 2 | Wooden feeder recipe too expensive | **done** `b9c7429` |
| 3 | Survey radius does not match its numbers | **done** `9f42a82` |
| 4 | Felling dead wood should be free | **done** `01c2446` |
| 5 | Harvesting carries a hidden penalty | **done** `b07fad5` |
| 6 | Stashes spawn behind trees | **done** `dee34e1` |
| 7 | Squirrels walk underneath the engineer | open — needs prototyping |
| 8 | Research tree icons for four technologies | open — art work |
| 9 | Gate nut harvesting behind a technology | superseded — became milestone 6.5 |
| 10 | Harvesting should take one interaction | partly addressed — needs tester confirmation |
| 11 | Feeder coverage preview while placing | open |
| 12 | Stash Locator equipment | open — needs a plan |
| 13 | Efficiency modules extend survey range | open — idea, needs a plan |
| — | Nut tree wood yield | **done** `956743b` |
| — | Automated nut harvesting | designed, not built — milestone 6.5 |

Work not from this list that came out of it: the nut yield raise (`8af758e`), the feeder scoring
rework (`be00e16`, `119c73a`, `d44c0a6`), canopy-based trust (`0458f8f`), and a carried-loot leak found
while answering a question about missing items (`1dd01a6`).

## Effort scale

| Label | Meaning |
| --- | --- |
| **XS** | One-line data-stage edit plus a test. |
| **S** | Single file, no design decision. |
| **M** | Touches runtime logic or needs a design choice made first. |
| **L** | New subsystem or renders/UI; needs a written plan and a playtest gate. |

---

## Bug and balance fixes

### 1. Wooden feeder is gated behind green science — XS — DONE (`b9c7429`)

Item 8. The strongest playability complaint: the player accrues squirrel karma from early wood
harvesting with no available mitigation.

`wildlife-diversion` unlocks `squirrel-feeder` and costs `automation-science-pack` +
`logistic-science-pack` (`prototypes/technology.lua:61-80`). `arboriculture` is automation-only,
count 12 (`:41-59`).

Fix: move the `squirrel-feeder` unlock effect to `arboriculture`. Test: assert the recipe is enabled
after researching `arboriculture` alone.

### 2. Wooden feeder recipe is too expensive — XS — DONE (`b9c7429`)

Item 9. Currently `wood ×8 + iron-stick ×4` (`prototypes/recipes.lua:16-26`). Requested:
iron plates instead of iron sticks, and only 1 wood. Pure data edit; pairs naturally with #1 as one
"early-game affordability" commit.

### 3. Survey station radius does not match its numbers — S/M — RESOLVED

Item 17, and the cleanest *confirmed* bug in the list — a real geometry mismatch, not a perception
problem.

The overlay draws a circle of `survey_station_exact_radius = 24` tiles
(`scripts/selection/survey.lua:313,336`), but the reported metrics are aggregated per **region**, and
a region is `region_chunk_span 2 × chunk_size 32 = 64` tiles square (`scripts/constants.lua:5-7`).
The player sees a 48-tile-wide circle while the numbers describe a 64-tile square.

Two ways out, and this is a design choice, not a bug with one right answer:

- **Draw the region footprint** the numbers actually describe (a 64×64 box, possibly the whole
  surveyed cluster). Honest, but the overlay stops being a tidy circle.
- **Restrict the numbers to r=24** so the reported metrics match the drawn circle. Keeps the visual
  but means recomputing metrics over a non-region area, which fights the region model.

Recommendation: draw the region footprint. The region grid is the mod's actual unit of ecology, and
`selection/survey.lua` already resolves a cluster; bending the numbers to a circle would duplicate
the scoring logic.

**Resolved** by drawing the region footprint. `survey.render_overlay` now draws one fill and one outline
per surveyed region from `cluster.member_regions`, using the existing `regions.region_area` helper, and
both `survey_station_exact_radius` circles are gone. That constant was never the surveyed area at all —
it is the range within which a player can trigger a survey (`survey.lua:405`), which is why drawing it
as coverage was misleading rather than merely imprecise. It still serves that purpose, unchanged.

The regression guard is in `tests/milestone1_test.lua`: it walks the overlay's render objects, asserts
every rectangle matches a surveyed region's exact bounds, and asserts no remaining circle is as large as
`survey_station_exact_radius`.

### 4. Felling dead wood should not incur a penalty — M — RESOLVED

Item 10. `scripts/runtime.lua:165` applies `regions.note_tree_loss` to **any** `entity.type == "tree"`.
Vanilla dead props (`dead-dry-hairy-tree`, `dead-grey-trunk`, `dry-tree`, `dead-tree-desert`) are all
type `tree`, and the mod special-cases none of them — grep for those names returns only the
`clone_tree("dry-tree", …)` calls that build mod entities (`prototypes/entities.lua:528,540`).

Not a one-liner because the same blind `type == "tree"` filter also drives
`regions/recompute.lua:127-130`'s `tree_count`. Decide whether dead props should be excluded from the
canopy score too, or only from the loss penalty — otherwise felling dead wood stops costing karma but
still lowers measured canopy, which is the same complaint in a different place.

**Resolved**, both halves. `constants.dead_tree_entity_names` lists the four vanilla dead props and
`constants.is_dead_tree_name` indexes them; `runtime.lua` skips `note_tree_loss` and the deforestation
hint for those names, and `recompute.lua` subtracts them from `tree_count` alongside saplings.

Listed by name deliberately rather than inferred from the base prototype: `nut-tree-harvested` and
`nut-sapling` are both `dry-tree` clones, and a structural rule would have swept up picked nut trees —
silently deleting the canopy credit that the harvest-is-free work depends on.

Tests in `tests/milestone2_test.lua` mine each dead prop through the real mined-entity event and assert
no penalty, with a living tree mined in the same region as the contrast case, so a passing result cannot
come from an already-clean region. A second test asserts dead props do not move `tree_count`,
`canopy_score`, or `forest_health`.

### 5. Harvesting nuts carries a hidden penalty — M — DONE (`b07fad5`)

Item 12. **The tester is right, and the cause is not where you would look.**

The direct path is already clean: `runtime.lua:139-149` returns before `note_tree_loss`, so
harvesting logs no tree loss. But `recompute.lua:142-147` counts `nut_tree_count` **by name**, and
harvesting converts `nut-tree` → `nut-tree-harvested`. That count feeds
`nut_tree_bonus = nut_tree_count × 4`, capped at 20 (`constants.lua:19-20`), which is a term in both
region health (`recompute.lua:242`) and the score at `:263`.

So each harvested tree silently removes up to 4 points of region health until it regrows. Generic
`tree_count` is unaffected — `nut-tree-harvested` clones `dry-tree` and is still type `tree` — which
is exactly why this is invisible from the harvest code path.

Design decision required: should `nut-tree-harvested` retain partial nut-tree credit (it is still a
living nut tree, just picked), or should the bonus track only fruiting trees? Recommend partial
credit; a picked tree is not deforestation.

### 6. Stashes spawn behind trees — M — RESOLVED

Item 7. `find_stash_position` (`scripts/squirrels/stash.lua:122-158`) only ever asks
`can_place_entity`, which tests **collision boxes**. Tree sprites extend far above their collision
box, so a stash placed just south of a trunk collides with nothing and renders fully occluded — and
is unlootable without felling the tree.

Fix is a placement bias, not a collision fix: reject candidates that have a tree within a small
radius at lower `y` (i.e. in front of the stash in draw order), or prefer clearings outright. The
radial scan at `:131-149` is already the natural hook. Needs a behavioral test that a stash placed
next to a tree ends up visible rather than occluded.

**Resolved** as a placement bias. `is_canopy_occluded` rejects any spot with a trunk to its **south**
within `squirrel_stash_occlusion_reach` (3.5 tiles) and `squirrel_stash_occlusion_width` (1.5 tiles).
South is the direction that matters: Factorio draws entities in `y` order, so a trunk with a greater `y`
is drawn *after* the stash, and its canopy — 2.2 tiles above centre on a vanilla tree, 1.5× that on a nut
tree — covers anything north of it.

The radial scan now prefers unoccluded spots and keeps the first merely-placeable one as a fallback, so
deep forest yields a hidden stash rather than no stash at all. Losing a squirrel's hoard would be worse
than hiding it.

Tests in `tests/squirrels/stash_test.lua` place a trunk two tiles south of the origin and assert the
chosen position has no trunk in its own shadow while remaining a legal placement.

Known limitation, pre-existing and unchanged: in forest too dense for any placement,
`find_stash_position` returns nil and `ensure_stash` declines to create a stash.

### 7. Squirrels walk underneath the engineer — M/L

Item 6. Squirrels set `collision_box = {{-0.15,-0.15},{0.15,0.15}}` but no `collision_mask`
(`prototypes/entities.lua:162`), so they inherit the unit default and pass straight through the
character.

Sized up deliberately: making units collide with the character is a known source of stuck pathing in
Factorio — squirrels can wedge against the player, against each other, or in belt-side gaps, and the
mod moves them constantly (`squirrels/roam.lua`, `belt.lua`, `flee.lua`). Prototype this behind a
throwaway save before committing to a mask change, and expect a dedicated playtest.

---

## New features

### 8. Research tree icons for four technologies — S/M (art-bound)

Item 1. All four still borrow vanilla art: `arboriculture` → `automation-1.png`,
`wildlife-diversion` → `logistics-1.png`, `wildlife-relocation` → `military.png`,
`ecological-stabilization` → `solar-energy.png` (`prototypes/technology.lua:42,62,106,124`).
`forest-surveying` uses `radar.png` and the tester specifically wants the Forest Survey Station
worked into that one.

Zero logic risk — the effort is entirely asset production, and per `AGENTS.md` only asset existence is
statically testable. Follow `docs/factorio-art-style-reference.md`; the existing
`docs/reference/pixellab/` material is the obvious starting point.

### 9. Gate nut harvesting behind a technology — M — SUPERSEDED

Item 14. New technology plus a gate on harvesting. Currently any player can mine a `nut-tree` for
`nut ×5` from tick zero (`prototypes/entities.lua:521-526`). Factorio has no native "mining requires
research" hook for trees, so this needs a runtime approach — intercept the harvest in
`runtime.lua:139` and refuse (or yield nothing) until researched, with player feedback.

### 10. Harvesting should take one interaction, not three — M — PARTLY ADDRESSED

Item 13. Read together with #5 and #9 — the tester is describing the whole teardown sequence:
mine `nut-tree` → nuts, it becomes `nut-tree-harvested`; mine *that* → `wood ×1`
(`prototypes/entities.lua:531-537`); then the stump remains. Three interactions where they expected
one harvest. `mining_time = 0.55` is not the problem, so this is a flow redesign, not a constant tweak.

**Cluster these three.** Items #5, #9, and #10 all rewrite the nut-harvesting loop; doing them as one
milestone with a single playtest is far cheaper than three separate passes over the same code.

### 11. Feeder coverage preview while placing — M/L

Item 15. Two parts, and the second is the expensive one: show the held feeder's range, **and** show
the range of already-placed feeders in view so belt coverage can be planned.

The mod already has selection-overlay machinery to borrow from (`scripts/selection/`,
`survey.lua`'s radius rendering). The cost is the live-update loop — tracking the held item, the
player's view, and every feeder in it, redrawn as the cursor moves, without leaking render objects.

### 12. Stash Locator equipment — L, needs planning

Item 16. Researchable "metal detector" for stashes. Largest item by a distance: new equipment
prototype and armour-grid integration, a new technology, a detection/direction indicator UI, plus a
power draw balance pass. Stash positions already live in `storage` via
`scripts/squirrels/stash.lua`, so the data is there — the work is all equipment, rendering, and
feel-tuning.

Do not start this without a written plan and an explicit playtest gate.

### 13. Efficiency modules extend the survey station's range — L, needs planning

Source: `planning/Todo.md`, not `Todos.txt`. Idea: inserting efficiency modules into a Forest Survey
Station increases the area it surveys.

The station is a deep copy of the vanilla radar (`prototypes/entities.lua`, `create_survey_station`).
`RadarPrototype` has no `module_slots` in Factorio 2.1; only crafting machines, labs, mining drills,
beacons, rocket silos and agricultural towers do. So the engine offers no module slots here, and there
are two ways in:

- **Rebase the station on a prototype type that has module slots**, for example a lab or an assembling
  machine with no recipe. This loses the radar behaviour the station inherits today.
- **Keep the radar and add a script-managed module inventory**, for example a hidden companion entity or
  a custom GUI slot. The engine then applies no module effects; the mod reads the inserted modules and
  sets the range itself.

Range today is counted in regions: `survey_cluster_search_radius = 1` (`scripts/constants.lua`). Modules
would raise that per station, so the overlay from #3, which draws `cluster.member_regions`, would grow
with no change. The scoring and the region model stay as they are.

Open design questions: why efficiency modules (they lower power use in vanilla, so the theme does not
match range), how many slots, how much range each module adds, and whether a larger range should cost
more power.

---

## Needs clarification from the testers

Two items cannot be sized without knowing what was actually observed. Both were left un-sized rather
than guessed at.

### Nut tree wood yield (item 11) — RESOLVED

"Der Nussbaum sollte 5 Holz beim fällen geben statt 4." Nothing in the code produced 4 wood from a nut
tree: mining `nut-tree` yields `nut ×5` and no wood, and `nut-tree-harvested` yielded `wood ×1`.

Settled by decision rather than clarification: a nut tree now yields the **same wood as any vanilla
tree** (4), taken by felling the picked tree. The tester's "5 instead of 4" was most likely a vanilla
tree misread as a nut tree; parity with ordinary trees is the rule that makes the request moot either
way. Harvesting stays wood-free and renewable — see the Nut Tree section in `docs/SPEC.md`.

### "3x hauen" (item 13)

Sized above as the three-stage teardown, which is the reading the code supports. Worth confirming
directly — if they instead meant the single mining action *felt* like three, that is a
`mining_time`/feedback tweak and drops to XS.

---

## Suggested sequence

1. **Early-game affordability** — #1, #2. Two data edits, immediately unblocks the "unspielbar"
   complaint.
2. **Survey clarity** — #3. Confirmed bug, self-contained, decide the overlay question first.
3. **Penalty correctness** — #4, and #5 if the nut-bonus decision is made.
4. **Nut harvesting rework** — #5, #9, #10 as one milestone with one playtest.
5. **Presentation** — #6 stashes, #8 tech icons. Independent, parallelisable.
6. **Planned features** — #11 coverage preview, then #12 Stash Locator, then #13 survey modules. All need plans;
   #7 (collision) fits here too since it needs prototyping and its own playtest.
