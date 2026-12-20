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

## Settled decisions

All open questions are resolved. Summary, with the reasoning that decided each:

| Question | Decision |
| --- | --- |
| Architecture | **Path B** — custom harvester, no `plant` conversion |
| Harvest radius | **8 tiles** |
| Nut yield per harvest | **10**, manual and automated alike (implemented) |
| Power | **Electric**, consistent with the survey station |
| Technology | **Ecological Stabilization** |
| Also plants saplings? | **No** — harvest only |
| Is the machine raidable? | **No** — the output belt carries the risk |
| Chassis | **`assembling-machine`** |

### Shape of the machine

1. **Power source — SETTLED: electric.** Consistent with the `Forest Survey Station`, no fuel
   logistics. A wood-burning variant was considered and rejected as more work for a thematic flourish,
   with the added problem that wood is already the scarce early resource.
2. **Base prototype — SETTLED: `assembling-machine`.** This choice was blocked on whether the machine
   needed to be raidable, and stopped being contested once raiding moved to the belts (see below).
   With no theft plumbing required, the chassis is chosen purely on mechanics: native electric energy,
   a working animation, and an output inventory inserters already understand.

   One thing to verify during a spike: whether a recipe-less assembling machine exposes a writable
   output inventory, or whether a fixed dummy recipe is needed to create the output slots. If neither
   works, the fallback is a `container` chassis with a paired hidden `electric-energy-interface`, at the
   cost of keeping the pair in sync across build, mine, blueprint, undo, and death.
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

4. **Must it refuse to fell — SETTLED: yes.** Automation harvests only and never takes wood, so the
   "harvesting is free, felling costs standing" rule in `docs/SPEC.md` holds for machines exactly as it
   does for the engineer.
5. **Is automated harvesting ecologically free — SETTLED: yes, identical to manual.** Both go through
   `habitat.harvest_nut_tree`, so they cannot diverge. If automation were cheaper or dearer than doing
   it by hand, players would farm whichever scored better and the ecology numbers would stop being
   explicable.
6. **Do squirrels raid it — SETTLED: no, and nothing needs building.**

   The machine stays honest infrastructure. The vulnerability lives on the **output belt** instead, and
   that mechanic already exists: `targeting.lua:95-118` scans transport line contents and scores every
   item, and `item_desirability` gives nuts **+75** (`targeting.lua:48`) — tied with raw fish for the
   highest bonus in the mod, ahead of science packs at +60 and circuits at +45. Belt targets are found
   within `squirrel_belt_target_radius` (128 tiles).

   So a belt of nuts is already the single most enticing thing a squirrel can find. Automating collection
   turns the output line into a squirrel magnet with no new code, and the player's problem becomes belt
   routing and feeder placement along it rather than defending a building.

   This is better than making the machine a target: a raidable harvester reads as automation being
   penalised, whereas a raidable belt is an ordinary Factorio logistics problem. It also means the
   pressure already exists for anyone belting nuts by hand — the harvester just makes it matter at scale.
7. **Does it also plant — SETTLED: no.** Harvest only. Planting saplings from stored nuts would close
   the circular-economy loop in one building, but it overlaps the planned Robot Tree Farm integration in
   milestone 6 and would duplicate that scope.

### Progression

8. **Technology — SETTLED: `Ecological Stabilization`.** That technology currently unlocks nothing for
   players without `robot_tree_farm_update`, having handed the steel feeder to `Wildlife Diversion`. A
   150-science research that visibly does nothing is a defect on its own, and late-game harvesting
   automation fits its cohabitation theme.
9. **Cost and tier.** Follows from 8: no new technology, no new prerequisites. The recipe cost is open
   and should be set during implementation against the survey station as a reference point.

## Milestone framing

This is an L-sized feature: new entity, new runtime subsystem, recipe, plus tests. No new technology is
needed. Tracked as milestone 6.5 in [docs/planned.md](planned.md), with
`manual testing/milestone-6.5-nut-harvesting-automation.md` as the playtest gate.

It sits after milestone 6 because it depends on `Ecological Stabilization` existing and on the feeder
tiers being settled, and before milestone 7 because food-chain work assumes the nut economy is stable.

## Implementation sketch

For whoever picks this up. Not prescriptive, but these are the seams the existing code already offers.

- **Prototype**: `assembling-machine` chassis, electric, ~100kW to match the vanilla tower's order of
  magnitude. `radius_visualisation_picture` so placement shows the harvest area, following the pattern
  the survey station already uses for its footprint overlay.
- **Runtime**: a new package `scripts/harvester/` with `module.lua` as the hub, per the package
  convention in `AGENTS.md`. Register its tick handler in `scripts/runtime.lua` only — no
  `script.on_event` inside the module.
- **Harvest call**: reuse `habitat.harvest_nut_tree(entity, tick)` verbatim. It already converts the tree
  to `nut-tree-harvested`, schedules regrowth, and marks the region dirty. Do not reimplement.
- **Scan cost**: the throughput ceiling is biological, so the scan can be slow. Poll on a long interval
  rather than every tick, and stagger harvesters the way the regions refresh queue (`scripts/regions/queue.lua`)
  staggers region refreshes.
- **Tests**: `tests/harvester/module_test.lua`. Build a harvester and real nut trees on a real surface,
  advance ticks, and assert nuts appear in its output while the trees become `nut-tree-harvested`. Assert
  it never produces wood and never removes a tree. Assert an unpowered harvester does nothing.
