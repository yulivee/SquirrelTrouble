# Squirrel Trouble Milestones

This file holds the order and the status of the work. The vision, the rules of the game, and the v1 scope
are in [Roadmap.md](Roadmap.md), and open design questions are in [QUESTIONS.md](QUESTIONS.md).

## Delivery Principles

- Preserve vanilla progression and keep squirrel systems legible.
- Ship in thin vertical slices so the ecology loop is testable before late-game systems exist.
- Prefer event-driven bookkeeping plus scheduled regional recomputation over broad per-tick scans.
- Keep scenario-specific setup separate from reusable ecology and squirrel runtime code so future extraction remains possible.
- External dependency mods are acceptable when they reduce duplicated ecology work, but their mechanics must be gated through this mod's own research and feedback loops instead of introducing parallel progression.

## Implemented Milestones

| Milestone | Still open |
| --- | --- |
| 0. Scaffold And Harness | judgment of the custom art, see the playtest |
| 1. Region Ecology Foundation | one playtest item |
| 2. Nut Economy And Habitat Recovery | Arborist and tree healing, moved to 6.6; one playtest item |
| 3. Squirrel Runtime Foundation | nothing |
| 4. Visible Squirrels And Nuisance Loop | two playtest items |
| 5. Retaliation And Relocation Foundation | relocation redesign, moved to 6.6 |
| 6. Mitigation, Feedback, And Nonlethal Control | playtest, a hard stop before Milestone 7 |

The playtests are in `manual testing/`.

## Open Milestones

### 6.5. Automated Nut Harvesting

Status:

- designed, not implemented
- design and open questions in [#43](https://github.com/yulivee/SquirrelTrouble/issues/43)

Hard stop before Milestone 7: mandatory in-game playtest.

Nut collection is currently a fully manual engineer task. In true Factorio fashion it should become
automatable, in the spirit of Gleba's agricultural towers, without turning nut trees into an infinite
extraction source.

Playtest focus:

- confirm harvester throughput feels worth its cost against harvesting by hand
- confirm a radius of 8 covers a plausible planted grove without looking oversized
- confirm belts of nuts attract squirrel theft strongly enough to make output routing a real decision
- confirm automation never fells trees and never bypasses the regrowth timer
- confirm `Ecological Stabilization` now reads as a technology worth researching

Deliverables:

- add an electric `assembling-machine`-chassis harvester with a radius of 8 that harvests mature nut
  trees only, unlocked by `Ecological Stabilization`
- reuse `habitat.harvest_nut_tree` so automated and manual harvesting cannot diverge in yield or in
  ecological cost
- keep nut trees on `type = "tree"`; do not convert them to `type = "plant"`, which would break canopy
  counting in `regions/recompute.lua` and seeding in `habitat/seeding.lua`
- leave the machine itself unraidable and let existing belt theft supply the pressure
- write a playtest for the judgments listed in [#43](https://github.com/yulivee/SquirrelTrouble/issues/43) once the harvester exists

Exit criteria:

- nut collection can be automated without the engineer standing in the grove
- the throughput ceiling stays biological: `trees_in_radius × 10 nuts` per
  `nut_tree_harvest_regrowth_time`, never more
- automation harvests but never fells, so felling remains the only act that costs ecological standing
- a belted nut line is visibly a squirrel magnet
- `Ecological Stabilization` unlocks something real for players without `robot_tree_farm_update`

### 6.6. Tree Planting, Tree Healing, And Relocation Redesign

Status:

- planned; these parts of milestones 2, 5, and 6 are not in the mod yet
- the order relative to 6.5 is not decided

Open questions to settle during implementation: see [QUESTIONS.md](QUESTIONS.md#milestone-66).

Playtest focus:

- confirm replanting and healing both read as ways to restore a forest
- confirm damaged trees, valid targets, and successful healing are easy to recognize
- confirm relocation feels like real wildlife management and not like instant squirrel removal

Deliverables:

- check that `Arborist` supports the Factorio version of the mod, then declare it as a dependency
- patch the planting content of `Arborist` into the `Arboriculture` technology, so that tree planting has no parallel tech path
- integrate `nut-tree` and `nut-sapling` into this general planting flow
- add a tree-healing tool for damaged trees and eligible stumps
- replace the click-to-relocate interaction with the design that answers the open question

Exit criteria:

- tree planting unlocks only through our own tech tree
- the player can recover from early deforestation by replanting and by healing
- relocation no longer reads like squirrel deletion

### 7. Food Chain And Scenario Feedback

Hard stop before Milestone 8: mandatory in-game playtest.

Open questions to settle during implementation: see [QUESTIONS.md](QUESTIONS.md#milestone-7).

Playtest focus:

- confirm biters visibly chase and eat squirrels often enough to communicate the food chain without collapsing squirrel populations
- confirm biter-eaten squirrels do not trigger mourning or retaliation
- confirm researched squirrel facts in Tips and Tricks actually help players understand escalation, feeding, and predation

Deliverables:

- implement visible biter-on-squirrel predation when players are near enough to witness it
- ensure natural squirrel predation does not count as player-caused harm and does not trigger retaliation
- compensate natural predation through normal forest-side squirrel refill so the food chain remains readable without destabilizing the scenario
- add researched squirrel facts and Tips and Tricks entries for ecology, predation, feeders, relocation, and violence escalation
- add reusable endgame metric aggregation for the later rocket-launch ecological summary

Exit criteria:

- natural predation is clearly distinguishable from player-caused squirrel harm
- squirrel facts teach the intended ecology instead of leaving players to guess at the food chain
- the backend is ready for military escalation and rocket-launch summary work

### 8. Global Squirrel Evolution And Destructive Escalation

Hard stop before Milestone 9: mandatory in-game playtest.

Open questions to settle during implementation: see [QUESTIONS.md](QUESTIONS.md#milestone-8).

Playtest focus:

- confirm peaceful runs still stay mostly in nuisance territory
- confirm military escalation raises global squirrel evolution in a way the player can understand
- confirm restoring forests and feeders calms current destruction without resetting learned escalation
- confirm machine infestation and factory misplanting keep squirrels relevant through midgame and lategame

Deliverables:

- implement global `Squirrel Evolution` tracking and expose it through debug and later survey feedback
- tie player-caused squirrel violence to permanent global evolution increases
- make rising evolution unlock smarter and more destructive squirrel behavior without replacing local unrest as the trigger for current flareups
- implement pressure-scaled nut misplanting so it starts rarely at light pressure and becomes common under heavier pressure
- implement machine infestation as nuisance level 2 and the first true destruction-adjacent military-route escalation
- implement the first squirrel-evolution-driven sabotage behaviors needed for MVP, beyond infestation if playtests show infestation alone is insufficient
- ensure infestation can be calmed or suppressed through ecology recovery even though evolution itself does not reverse
- keep any added sabotage local, telegraphed, and diagnosable

Exit criteria:

- peaceful and militarized runs feel meaningfully different
- the player can de-escalate active destruction through recovery tools without erasing global squirrel evolution
- infestation, misplanting, and any included sabotage are disruptive enough to matter in larger factories without feeling arbitrary or impossible to diagnose

### 9. Rocket-Launch Ending And Ecological Summary

Hard stop before ship: mandatory endgame playtest.

Open questions to settle during implementation: see [QUESTIONS.md](QUESTIONS.md#milestone-9).

Playtest focus:

- confirm the player understands that rocket launch ends the scenario
- confirm the final ecological summary reflects long-term stewardship rather than just the final map snapshot
- confirm the ending summary makes ecological failure legible even without peace-zone systems

Deliverables:

- trigger the scenario ending on rocket launch
- evaluate industrial success and ecological stewardship at rocket launch
- present a squirrel-specific ending summary with stewardship scoring and outcome messaging
- create and use the milestone manual playtest to validate endgame readability and ending flow

Non-coding design TODO:

- shape the final ecological scoring model before implementation is locked:
  - decide score categories and weights
  - decide how strongly long-term damage outweighs last-minute cleanup
  - decide how much squirrel deaths, pollution trend, habitat loss, and recovery each matter
  - decide what score output the player actually sees at the ending screen

Exit criteria:

- rocket launch ends the scenario cleanly
- the ecological summary reflects long-term stewardship rather than a final-map snapshot exploit
- the MVP ending reads clearly even without peace-zone-based truce logic

### 10. Post-V1 Extensions

Potential later upgrades:

- peace zones and sanctuary-region scoring
- `Nauvis Truce Victory` as the formal peace-zone-based best ending
- relocation drones as a non-MVP mitigation system, even though the implementation already exists and can be retained
- optional survey-station range upgrades through custom tuning or module-driven mechanics, with explicit extra power cost, only after v1 baseline survey UX is stable
- localized power-cable chewing on forest-edge poles, only if machine infestation alone does not provide enough evolved destruction pressure
- squirrel beacons as a possible relocation mechanism, but only if anti-abuse testing proves they cannot trap squirrels in loops

Hold until v1 is readable and stable:

- natural nut tree propagation by healthy colonies beyond the minimal v1 baseline
- population growth and colony scaling
- stronger biter passivity inside peace zones
- multiplayer-specific hardening
- train-adjacent squirrel hazards
- chest reordering at extreme collapse

## Main Risks

- `Tree` and `unit` prototype work carries the highest content risk because it needs art-safe placeholders or generated assets.
- Belt interaction can become unfair fast if action cooldowns and target cooldowns are missing.
- Peace zones are easy to overtune; keep v1 local and conservative.
- Scenario-first worldgen requirements are important enough that they should not be deferred until after squirrel behavior exists.
