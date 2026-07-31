# Automated Nut Harvesting — Design Proposal

Written 2026-07-31 from playtester feedback item 14, reinterpreted: not "gate manual harvesting behind
research" but "research unlocks *automatic* harvesting", in the spirit of Gleba's agricultural towers.
Manual harvesting stays free and available from tick zero, which also dissolves the bootstrap problem
that a research gate on manual harvesting would have created (nut trees are the only nut source, and
nuts are needed for both saplings and feeder stocking).

Not in the roadmap today. `docs/planned.md` plans Robot Tree Farm integration for *planting and
healing* (milestone 6 area), never for nut collection.

Nothing is implemented. This document exists to settle the open questions before code.

## The engine constraint

- The `agricultural-tower` prototype **type** is engine-level in 2.0, so a tower can be defined without
  Space Age. Only the vanilla tower *instance* lives in `space-age/prototypes/entity/entities.lua:1248`.
- Agricultural towers harvest entities of `type = "plant"`. The `plant` type is used only by Space Age
  content (`space-age/prototypes/entity/plants.lua`).
- Our `nut-tree` is `type = "tree"`, cloned from `tree-05`.

So the tower cannot harvest our nut trees as they currently exist. That produces two paths.

## Path A — make nut trees `plant` and use a real agricultural tower

Convert `nut-tree` to `type = "plant"` with engine growth, and define a mod agricultural tower.

Upside: the engine does harvesting, growth timing, and belt output natively. Maximally "true Factorio",
and the tower's radius visualisation and planting behaviour come for free.

Cost, and it is substantial:

- Every region query filtering `type = "tree"` breaks. `regions/recompute.lua` counts canopy that way,
  and `habitat/seeding.lua` converts ordinary trees into nut trees on that basis. Plants are not trees,
  so nut trees would silently stop counting as canopy — directly undermining the habitat model we just
  spent this session tightening.
- The custom regrowth system (`harvested_nut_tree`, `schedule_entity_replacement`,
  `nut_tree_harvest_regrowth_time`, `recover_ready_harvested_nut_trees`) overlaps engine plant growth.
  One of the two has to go, and ours is what the trust/health scoring is built on.
- `harvested_nut_tree_count` and the "picked trees keep their nut credit" rule would need re-expressing
  in terms of plant growth stages.
- Space Age interaction needs checking: defining an `agricultural-tower` in base while Space Age is
  active may collide with its tower recipes, technology, or fast-replace group.

## Path B — custom harvester entity with runtime logic

A new building that periodically scans its radius for mature nut trees and harvests them by calling the
existing `habitat.harvest_nut_tree`, depositing nuts into its own output inventory for inserters and
belts to take.

Upside: no prototype-type change. Canopy counting, seeding, regrowth, and the nut-credit rule all keep
working exactly as they do now. Reuses the harvest path that is already tested, so automated and manual
harvesting cannot diverge in behaviour or in ecological cost.

Cost: the scan/throughput loop is ours to write and to keep cheap, and radius visualisation plus output
plumbing need doing by hand rather than inherited from the tower type.

## Recommendation

**Path B.** Path A trades a working, freshly-tuned habitat model for engine convenience, and the first
thing it breaks is canopy counting — the exact signal we just made trust depend on. Path B is more Lua
but leaves every invariant intact, and it keeps base-game support without Space Age gating.

Path A stays worth revisiting if nut trees ever need to interact with real agricultural towers for
cross-mod reasons. It should not be attempted as part of this feature.

## Open questions to settle before implementation

Grouped by how much they change the build.

### Shape of the machine

1. **Power source.** Electric is the Factorio default and simplest. A burner variant consuming wood
   would be thematically pointed — you feed the forest's own wood to the machine that picks its
   nuts — but burner logic plus fuel logistics is more work.
2. **Base prototype.** `assembling-machine` gives energy handling, a working animation, and an output
   inventory inserters already understand, at the cost of a fake recipe. A plain container plus an
   energy interface is lighter but has no natural "working" state.
3. **Radius and rate — SETTLED: radius 8, yield 10.**

   Density was measured rather than assumed. The nut tree's collision box is `tree-05`'s
   `{{-0.4,-0.4},{0.4,0.4}}` scaled by `nut_tree_visual_scale = 1.5`, giving **1.2 × 1.2 tiles** — it is
   *smaller* than a Gleba yumako tree (1.6 × 1.6) and can be planted tighter. The sprite is 1.5× a
   vanilla tree, but that is drawing, not footprint.

   The real gap was yield. On an identical 5-minute cycle a yumako tree drops **50** fruit; a nut tree
   dropped **5**. That 10× difference is why a vanilla-style `radius = 3` tower would feel useless here,
   and it also made the mod's core mitigation tedious by hand: four harvests to reach
   `stocked_feeder_threshold` (20) and forty to fill a steel feeder (200).

   Chosen package: **yield 10, radius 8.** Two harvests now stock a feeder past threshold. Radius 8
   covers a modest plantation (~17 × 17 tiles) without being an implausible 33-tile building.

   The yield applies to **manual and automated harvesting alike** — both read the same `minable`
   definition, so they cannot diverge and the scoring stays explicable. Implemented; the radius is for
   the harvester when built.

   Throughput ceiling remains biological, not mechanical: `trees_in_radius × 10 nuts / 5 minutes`
   regardless of scan speed, because regrowth is fixed at `nut_tree_harvest_regrowth_time`.

### Behaviour

4. **Must it refuse to fell?** Assumed yes: automation harvests only, never takes wood, so the
   "harvest is free, felling costs standing" rule holds. Confirm.
5. **Should automated harvesting stay ecologically free?** Assumed yes, identical to manual. If
   automation were cheaper or dearer than doing it by hand, the two would diverge and the scoring would
   stop being explicable.
6. **Do squirrels raid it?** A machine sitting on a pile of nuts is an obvious theft target, and the mod
   already scores chests by desirability. Making the harvester raidable would create a genuinely funny
   pressure loop — automate collection, then defend it — and reinforces that squirrels are participants
   rather than scenery. This is the most interesting open question and the one most likely to be worth
   the feature on its own.
7. **Does it also plant?** Vanilla towers plant as well as harvest. Planting saplings from stored nuts
   would close the circular-economy loop, but it overlaps the planned Robot Tree Farm integration and
   should probably stay out of scope.

### Progression

8. **Which technology?** A new one, or fold into an existing ecology tech? Given `wildlife-diversion`
   now carries the steel feeder and `ecological-stabilization` is currently empty for players without
   Robot Tree Farm, the empty tech is a candidate home.
9. **Cost and tier.** Should follow whatever the answer to 8 is.

## Milestone framing

This is an L-sized feature: new entity, new runtime subsystem, new technology, plus tests. Per
`AGENTS.md` it needs a milestone entry in `docs/planned.md` and a manual playtest document, and the
playtest should be treated as a hard stop before further work on it — throughput and the raiding
question can only be judged in play.
