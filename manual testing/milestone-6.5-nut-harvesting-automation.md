# Milestone 6.5: Automated Nut Harvesting

- Default start: a mid-game save with `Ecological Stabilization` researched, a planted nut grove of at
  least 8 mature nut trees, electric power available at the grove, and a forest-edge squirrel population
  nearby.
- Recommended checkpoint save: a grove with belt access back to the base, so the output line can be
  routed either along the forest edge or away from it during testing.
- Scope: whether automated harvesting is worth its cost, reads as a sensible machine in-world, and makes
  the output belt a meaningful decision instead of a formality.
- Automated coverage already exists for: harvest yield per tree, that harvesting never records tree loss
  and never reduces forest health or squirrel trust, that picked trees keep their nut-tree credit and
  recover on the regrowth timer, that felling a picked tree yields vanilla tree wood and does cost
  standing, and that a harvester produces nuts without felling trees or acting while unpowered.

Note for the tester: this milestone is not implemented yet. Do not run this document until the harvester
ships; it is written ahead of implementation so the design intent is recorded while it is fresh.

## Harvester Presentation And Placement

Preconditions:
- Have one `Nut Harvester` in inventory and a mature nut grove to place it in.

Setup shortcuts:

```lua
/c game.player.force.technologies["ecological-stabilization"].researched = true
/c game.player.insert{name="nut-harvester", count=2}
/c game.player.insert{name="transport-belt", count=100}
/c game.player.insert{name="inserter", count=10}
/c game.player.insert{name="solar-panel", count=10}
/c game.player.insert{name="small-electric-pole", count=20}
```

Checklist:
- [ ] While holding the harvester, confirm its harvest radius is visible during placement.
- [ ] Confirm the radius of 8 looks proportionate to the machine and covers a plausible planted grove rather than an implausibly large area.
- [ ] Place the harvester in a grove and confirm its art and footprint read as a piece of forestry equipment, not a reskinned assembler.
- [ ] Confirm the machine shows a visible working state while harvesting and an idle state when there is nothing ripe.
- [ ] Confirm an unpowered harvester reads clearly as unpowered rather than as broken.

Pass condition:
- A player can tell at a glance what area the harvester serves and whether it is currently working.

## Throughput And Whether It Is Worth Building

Preconditions:
- One powered harvester in a grove of at least 8 mature nut trees, with an inserter and belt draining it.

Checklist:
- [ ] Watch a full regrowth cycle and confirm nuts arrive steadily rather than in one confusing burst.
- [ ] Confirm the harvester keeps up with a nut grove without the engineer standing in it.
- [ ] Compare against harvesting the same grove by hand and confirm the machine feels worth its build cost and power draw.
- [ ] Confirm output throughput is limited by how many trees are in range, not by the machine feeling arbitrarily slow.
- [ ] Confirm the trees in range visibly cycle between mature and picked states, so the grove looks worked rather than static.
- [ ] Confirm a harvester placed over ground with no nut trees does nothing and reads as misplaced rather than broken.

Pass condition:
- Automating a grove feels like the natural next step after harvesting by hand, and its output rate is understandable from what is on the ground.

## Automation Must Not Fell Trees

Preconditions:
- One powered harvester running in a grove, observed across several regrowth cycles.

Checklist:
- [ ] Confirm no nut tree is ever removed by the harvester, only picked and left standing.
- [ ] Confirm the harvester never produces wood.
- [ ] Survey the region before and after several cycles and confirm forest health and squirrel trust are not degraded by automated harvesting.
- [ ] Fell a picked tree by hand nearby and confirm that this does still cost standing, so the difference between harvesting and felling stays legible.

Pass condition:
- Automation is clearly a harvesting tool, and felling remains the only act that costs ecological standing.

## The Nut Belt As A Squirrel Magnet

Preconditions:
- A harvester output belt carrying nuts, and a forest-edge squirrel population within roughly 128 tiles
  of the belt.

Checklist:
- [ ] Route the nut belt along the forest edge and confirm squirrels come to it and steal from it.
- [ ] Confirm watching squirrels pick nuts off a moving belt is entertaining rather than merely annoying.
- [ ] Confirm theft from the belt is attributable: it is obvious what was taken and why squirrels came.
- [ ] Place stocked feeders along the belt run and confirm this measurably reduces belt theft in that stretch.
- [ ] Reroute the belt away from the forest edge and confirm theft drops, so routing is a real decision.
- [ ] Confirm belt theft is frequent enough to matter but not so relentless that belting nuts feels pointless.
- [ ] Confirm the harvester itself is not raided, and that this reads as sensible rather than inconsistent.

Pass condition:
- The output line, not the machine, is the interesting problem, and the player has real options for dealing with it.

## Progression Readability

Preconditions:
- A save where `Ecological Stabilization` has not yet been researched.

Checklist:
- [ ] Confirm `Ecological Stabilization` now visibly unlocks something in the research screen.
- [ ] Confirm the technology description matches what it actually grants.
- [ ] Confirm the harvester arrives at a point in progression where a player plausibly has a grove worth automating.
- [ ] Confirm the recipe cost feels proportionate next to the `Forest Survey Station`.

Pass condition:
- `Ecological Stabilization` reads as a technology worth researching rather than an empty late-game node.

## Known Limitations

- The harvester does not plant saplings. Planting stays with the Robot Tree Farm integration in
  milestone 6, and its absence here should not fail this milestone.
- Throughput is capped by `nut_tree_harvest_regrowth_time`, so a harvester in a sparse natural grove will
  look slow. That is intended: the fix is planting a denser grove, not a faster machine.
