# Squirrel Trouble Roadmap

This is the vision for the mod: what the game should become and why. It also describes parts that are not
built yet. The open milestones and their order are in the epic [#44](https://github.com/yulivee/SquirrelTrouble/issues/44).

Version: v1
Status: Working vision
Target: Vanilla Factorio scenario on Nauvis, no Space Age

## Premise

The engineer lands on Nauvis under normal vanilla Factorio rules, but the forests are inhabited by visible squirrel colonies.

Squirrels are not baseline enemies. They are part of Nauvis' ecosystem:

- forests support squirrels
- biters prey on squirrels
- squirrels tolerate respectful industry
- habitat loss creates hungry, disruptive squirrels
- violence against squirrels teaches the ecosystem to retaliate harder

The intended arc is:

1. The player enjoys cute wildlife.
2. Early deforestation and pollution create squirrel trouble.
3. The player learns to preserve and restore forests.
4. Violence creates a military escalation spiral that can be calmed, but not unlearned.
5. The player reaches spaceflight while proving that industry and ecology can coexist on Nauvis.

## Design Goals

- Preserve core vanilla Factorio progression and feel.
- Keep squirrels visible, readable, and memorable.
- Make squirrel interference serious enough that the player must respond.
- Make coexistence more effective than killing squirrels.
- Keep squirrel behavior understandable rather than arbitrary.
- Ensure the long-term solution is automatable, not manual busywork.
- Reward forest preservation and restoration with grounded ecological benefits.
- Make the biter-squirrel predator relationship visible enough that the ecosystem feels real in play.

## Core Principles

- Squirrels are nuisance-first, not default destruction enemies.
- Squirrels do not destroy trees; the player destroys habitat.
- `Squirrel Unrest` is local and reversible.
- `Squirrel Evolution` is global and irreversible.
- Peaceful management can calm a region again, but cannot erase learned escalation.
- Healthy forests should improve logistics and safety, not grant abstract production buffs.
- The scenario ends on rocket launch, with a squirrel-specific ecological evaluation.

## Simulation Model

The world is evaluated in forest regions.

Settled baseline:

- one forest region = `2x2` chunks
- all regional metrics use a `0-100` scale
- ecology updates every `10` seconds
- major events cause immediate spikes, then normal recovery and decay happen gradually
- squirrel simulation uses a hybrid model: full local simulation near players, simplified regional scoring elsewhere

Each forest region tracks these local values:

### Forest Health

Represents whether the region remains viable squirrel habitat.

Increases from:

- high ordinary tree density
- high nut tree density
- low pollution
- recent reforestation
- tree healing or stump recovery

Feeders deliberately do **not** raise forest health. A feeder is a diversion tool; a placed feeder says
nothing about whether the forest around it is intact. Feeders act on squirrel unrest, trust, and
habitat pressure instead, so reforestation stays the only way to raise the headline health number.

Dead wood is not habitat either. Vanilla dead props — `dry-tree`, `dead-tree-desert`,
`dead-grey-trunk`, `dead-dry-hairy-tree` — are prototype type `tree` but nothing lives in a dead trunk,
so they contribute no canopy and clearing them costs no standing. Both halves are required: if dead
trunks counted as cover, removing them would still lower measured canopy even with the penalty waived.

Decreases from:

- deforestation
- fire and combat damage
- high sustained pollution
- industrial sprawl with little remaining canopy

### Squirrel Unrest

Represents how desperate and disruptive the local colony currently is.

Increases from:

- recent tree cutting
- lack of nuts
- displacement from healthy forest
- empty feeders
- squirrel deaths
- heavy nearby pollution

Decreases from:

- stocked feeders
- healthy nut groves
- relocation into healthy forest
- time without conflict

### Squirrel Trust

Represents whether the colony sees the player as a tolerable neighbor.

Increases from:

- preserving forest belts and corridors
- maintaining stocked feeders
- restoring nut trees
- healing damaged groves
- relocating rather than killing squirrels

Decreases from:

- killing squirrels
- clear-cutting forests
- repeated rough handling
- prolonged local scarcity

Trust reads **standing canopy**, not only recent events. A region stripped of trees keeps low trust
after the felling events have decayed, because the habitat itself is gone — no tree, no home for the
squirrel. Trust therefore recovers only as slowly as the forest does.

Two deliberate consequences:

- Saplings buy no habitat trust. A sapling is not somewhere a squirrel can live, so it is excluded from
  canopy and registers only as reforestation intent until it matures.
- Trust uses the raw canopy score rather than `forest_health`. Health is a composite that already
  contains nut trees, saplings, pollution, and tree loss, all of which trust scores directly; feeding
  the composite in would count each of them twice. The tree-loss event weight is reduced to compensate
  for felling now also appearing as lost canopy.

### Habitat Pressure

Derived regional value controlling how disruptive squirrels become right now.

Pressure rises when:

- forest health is low
- canopy collapses near industry
- unrest is high
- feeders are empty
- pollution is high

Pressure falls when:

- forests are preserved or restored
- damaged trees are healed
- feeders are stocked
- nut trees are replanted
- squirrels are relocated into healthy forest

Design rule:

- light pressure causes belt nuisance and rare misplanting
- medium pressure causes more frequent theft and cleanup pressure
- high pressure unlocks machine infestation
- extreme pressure can unlock deeper sabotage only if squirrel evolution is also high

### Squirrel Evolution

Represents how much Nauvis' squirrel population as a whole has permanently adapted to player hostility.

It is:

- global
- raised mainly by player violence
- not reversible

Raised by:

- killing squirrels
- repeated direct attacks on squirrels
- repeated player-owned accidental kills such as trains, vehicles, turrets, or combat robots
- choosing dedicated anti-squirrel military tools

Not reduced by:

- reforestation
- stocked feeders
- relocation
- time without conflict

Design rule:

- forests and feeders can calm current unrest
- they cannot erase global squirrel evolution
- later habitat damage can therefore reactivate worse behavior faster if the player already taught squirrels war

## Core Entities

### Squirrel

Visible neutral wildlife unit.

Rules:

- spawns in forested regions
- should already inhabit healthy forests before the player arrives
- population upkeep should refill gradually, not in one burst
- ignored by normal turret targeting
- keeps its shy distance from the engineer and flees before contact
- stepping near or onto a squirrel is not rough handling and costs no standing
- can be killed by player-caused damage

### Nut Tree

Dedicated squirrel food tree.

Rules:

- appears naturally in some forests
- can be harvested for nuts
- regrows slowly from planted nuts
- can also spread slowly through squirrel nut-burying
- absorbs more pollution than ordinary trees

Harvesting and felling are separate acts with separate costs:

A harvest yields 10 nuts, so two harvests stock a feeder past `stocked_feeder_threshold`. The figure is
deliberate: at 5 nuts a feeder cost four harvests and a steel feeder forty, which made the mod's core
mitigation tedious by hand.

- **Harvesting** a mature nut tree yields nuts, leaves a picked tree standing, and regrows after
  `nut_tree_harvest_regrowth_time`. It costs nothing — no wood, no deforestation penalty, and the tree
  keeps its nut-tree credit toward region health and squirrel trust while picked. Harvesting is the
  only nut source and nuts stock the feeders that calm squirrels, so charging for it would make the
  mitigation loop undermine itself.
- **Felling** a picked nut tree yields the same wood as any vanilla tree, removes it permanently, and
  carries the normal deforestation penalty. Taking the wood is the choice that costs standing.

### Nut

Squirrel food and restoration resource.

Uses:

- stock feeders
- plant nut trees

### Squirrel Feeder

Wildlife diversion infrastructure.

Tiers:

- `Wooden Squirrel Feeder`: early, cheap, low-capacity
- `Steel Squirrel Feeder`: later, larger-capacity, higher-uptime

Rules:

- squirrels prefer stocked feeders over theft
- feeders visibly attract squirrels
- empty feeders increase disappointment and unrest
- feeder tiers differ by capacity, durability, uptime, and how much a stocked feeder counts toward
  unrest, trust, and habitat pressure, not by separate squirrel rulesets
- squirrels read every tier the same way; a steel feeder is a better installation, not a different
  promise to the animals

### Tree Treatment Kit

Nonlethal ecological restoration tool.

Rules:

- heals damaged trees and eligible stumps
- supports habitat recovery without replacing preservation
- should become automatable later if manual use is too burdensome

### Forest Stash

Visible squirrel stash in or near forests.

Rules:

- created only by squirrel actions
- stores stolen items
- stays visible and recoverable
- should feel like an ecological recovery point, not random clutter

### Relocation

Midgame nonlethal squirrel management tool. The player selects a squirrel and relocates it with `ALT+R`.
This interaction is not final: it reads too much like removing squirrels. Drones are a possible later
form, and v1 does not need them.

Rules:

- moves squirrels away from factory hotspots
- works only on squirrels
- works best when healthy destination forest exists
- should improve trust when used correctly
- should eventually integrate cleanly with home-colony reassignment after colony collapse

## Population And Food Chain

Squirrel populations scale with habitat quality rather than breeding buildings.

Regional population capacity depends on:

- total tree cover
- nut tree density
- feeder availability
- pollution level

Population grows slowly when:

- forest health is good
- feeders are stocked
- unrest is low
- pollution is manageable

Population declines when:

- habitat is lost
- squirrels are killed
- pollution stays too high
- food is unavailable

If a forest colony is destroyed badly enough that squirrels can no longer respawn there, that should create a food-chain imbalance:

- there are fewer squirrels available as prey
- nearby biters should redirect aggression toward player infrastructure more often
- replanting forests should therefore become an attractive indirect biter-defense strategy

### Colony Collapse And Home Reassignment

If a squirrel loses its home colony entirely, it should not become a meaningless orphaned actor.

Design intent:

- squirrels without a viable home should try to attach themselves to another colony if one can support them
- a newly planted or restored forest should be able to attract homeless squirrels back into peaceful cooperation
- if no viable home exists, homeless squirrels should become the most ferocious against player infrastructure
- even homeless squirrels still need retreat behavior, loot stashing, and somewhere to bury stolen goods

This requires explicit design for:

- what counts as losing a home colony
- how far squirrels can search for a replacement colony
- when they join a new colony versus remaining feral
- what stash or retreat behavior they use while effectively homeless

### Minimum Viable Forest

Squirrel respawn should require a minimum viable forest state.

Design intent:

- squirrel colonies should not instantly recover from total habitat collapse
- but the ecosystem should also not stay permanently empty without a clear player path to recovery
- restoring enough forest should reopen squirrel respawn and help rebalance nearby biter behavior

This needs an explicit game-facing definition, not just hidden tuning.

### Natural Predation

Squirrels are prey in the Nauvis ecosystem.

Rules:

- when the player is nearby, biters should occasionally visibly chase and eat squirrels
- this should teach the predator relationship without collapsing squirrel populations
- squirrels eaten by biters do not trigger mourning, retaliation, or trust penalties
- natural predation should be compensated through normal forest-side refill so squirrel presence stays stable enough for gameplay

Design intent:

- the player should understand that logging forests and killing squirrels also destroys a food source inside Nauvis
- biter retaliation should read as ecological consequence, not arbitrary faction logic

## Behavior And Escalation

Squirrel behavior is driven by two things:

- current local `Habitat Pressure` and `Squirrel Unrest`
- global `Squirrel Evolution`

### Calm

Healthy forest behavior.

Squirrels:

- wander inside canopy
- idle, gather, and socialize
- visit feeders and stashes
- may sit on a nearby forest-edge belt as a low-grade nuisance

### Curious / Mischievous

Triggered by nearby pollution, damaged forest edges, or moderate food pressure.

Squirrels:

- widen their wander radius toward the factory edge
- look at chests
- sit on belts and briefly block the place where they sit, while the belt keeps moving
- steal from belts and later retreat with loot
- may stash stolen goods in visible forest stashes
- may bury nuts in factory fringe areas

Misplanting rule:

- misplanting can happen already at light pressure
- it should be rare at first
- the higher the pressure, the more often it occurs
- it should remain a whole-game management problem

### Agitated

Triggered by rough handling or high unrest.

Squirrels:

- range farther from the forest
- throw nuts at the engineer
- become more disruptive and alert nearby squirrels

### Infesting

Triggered by high pressure plus sufficient squirrel evolution.

Squirrels:

- target vulnerable machines at forest edges or neglected corridors
- temporarily make machines inoperable or unreliable
- spread infestation if ignored

Design rule:

- infestation is nuisance level 2
- it is the main midgame/lategame answer to “simple theft no longer matters enough”
- it is not baseline behavior; it belongs to escalated or militarized colonies

### Militarized

Triggered by high global squirrel evolution plus renewed local unrest.

Squirrels:

- reactivate more destructive or sabotage-capable behavior
- coordinate more aggressively around high-value targets
- calm down again if the forest recovers
- do not forget what they learned

## Nuisance And Sabotage Actions

### Belt Sitting

- squirrels can move onto belt tiles and visibly ride them
- a squirrel blocks its place on the belt, which is the space of one item on one lane; the place moves with the belt, and the belt keeps moving
- calm squirrels prefer a free place; on a full belt, they pick up the one item in their place and put it back into this place when they leave
- at the end of the belt, and when robots are about to mine it, a squirrel hops off
- a belt that sends its contents to the circuit network counts each squirrel on it as one item with the name "Squirrel"; this is intended, and a tip tells the player about it after the research of the circuit network
- the player can choose "Squirrel" as a signal and as a filter: a splitter then sorts squirrels to one side, and an inserter leaves them alone or keeps grabbing at them, but nobody ever gets the item
- a dark tunnel scares squirrels: they never sit on an underground belt, and hop off before they reach one
- a thief on the belt in front can still take items from an underground belt
- belt sitting without theft should remain readable for several seconds
- stocked feeders should suppress belt sitting locally
- squirrels should reach belts by wandering outward from habitat, not by snapping to distant targets

### Belt Theft

- squirrels can steal from belts during visible nuisance bursts
- a thief takes items only from the belt where it sits, and from an underground belt that touches it; when the item is gone, it walks to another belt nearby and continues there
- carried item and carried count should be visible
- squirrels should retreat with loot toward forest stashes

### Chest Theft

- begins only at higher pressure
- should remain local and readable
- chest reordering stays an extreme-pressure escalation, not a baseline mechanic

### Machine Infestation

- unlocked by pressure plus squirrel evolution
- should disable or degrade machines temporarily rather than instantly demolishing them
- should become the main midgame/lategame squirrel headache on militarized runs

### Ground Dropping And Stashing

- interrupted squirrels may drop items on the ground
- successful thefts should often end in visible forest stashes
- lost goods should usually remain recoverable

## Theft Preference

Squirrels prefer items that are:

- shiny
- edible-looking
- mechanically valuable

Strong candidates:

- metals
- wood
- circuits
- science packs
- higher-tier crafted components

Implementation rule:

- use a computed desirability score
- squirrels prioritize the highest-scoring accessible target

## Military Route

The player can choose violence, but it is intentionally an escalation trap rather than a clean alternate strategy.

Rules:

- squirrels should remain poor military targets
- anti-squirrel violence solves an immediate annoyance while making future coexistence harder
- player-caused squirrel harm raises global `Squirrel Evolution`

Higher squirrel evolution can unlock:

- faster reactivation after fresh habitat damage
- smarter target selection
- coordinated incursions
- machine infestation as a stable sabotage layer
- localized cable chewing or similar sabotage if later needed

Calm versus forgetting:

- forests, feeders, and relocation can restore calm
- they do not erase squirrel evolution
- later deforestation can therefore revive worse behavior faster than before

## Violence And Retaliation

If the player kills a squirrel:

- show `Mother Nauvis mourns its squirrels.`
- spike nearby unrest
- apply a temporary trust penalty
- raise global squirrel evolution
- spawn a localized biter revenge wave from a nearby nest if one exists

Design intent:

- killing squirrels is possible
- killing squirrels is usually the wrong solution
- one accidental death should hurt, but not end the run

Important distinction:

- natural predation by biters does not trigger retaliation
- only player-caused harm feeds the military escalation loop

## Player Tools And Feedback

### Intended Player Tools

- preserve forest belts and corridors
- stock feeders
- plant nut trees
- heal damaged habitat
- relocate squirrels

### Feedback Rules

Players must be able to understand why squirrels are escalating.

Primary feedback channels:

- squirrel behavior itself
- visible biter-on-squirrel predation
- `Forest Survey Station`
- feeder usage and empty/full states
- clear death and retaliation messages
- researched Tips and Tricks entries

Region health is partly visible through researched inspection. It is not fully exposed from the start.

The survey station is the main observation tool and should expose:

- forest health
- squirrel unrest
- squirrel trust
- habitat pressure
- later, squirrel evolution as a long-term danger signal
- whether a region is still viable squirrel habitat or has fallen below squirrel-respawn viability

Design rule:

- if escalation is unreadable, the system will feel random and unfair
- if squirrel collapse causes biters to retarget the player more aggressively, the player needs clear enough feedback to understand why restoring forest helps

## Benefits Of Healthy Forests

Healthy forests should improve operations in grounded ways.

Operational benefits:

- lower pollution through trees and nut trees
- fewer squirrel nuisance events
- calmer factory edges
- more reliable logistics through less theft and infestation
- recoverable losses through visible stashes

### Peace Zones

Well-managed forests can create localized peace zones.

Requirements:

- high forest health
- high squirrel trust
- low unrest
- enough nut trees

Effects:

- reduced nearby biter aggression
- lower escalation pressure around sanctuary regions
- some nearby biters may become passive unless attacked in later versions

Design rule:

- peace zones must stay local
- they should create ecological safe pockets, not globally switch biters off
- they should reward coexistence locally, but never replace all military planning

## Research

The squirrel branch should stay compact and practical.

### Arboriculture

Unlocks:

- nut planting
- early nut tree management
- `Wooden Squirrel Feeder`

Harvesting nuts by hand needs no research. Nut trees are the only source of nuts, and both saplings and
feeders need them.

The feeder sits here, on automation science alone, so the player can answer early squirrel karma
before it becomes unrecoverable. Playtesting showed that gating it behind logistic science made the
mod effectively unplayable: early wood demand for poles and fuel generates karma with no available
mitigation.

### Wildlife Diversion

Unlocks:

- `Steel Squirrel Feeder`
- early squirrel Tips and Tricks entries

The progression reads as diversion first, cohabitation later: `Arboriculture` gives the cheap wooden
feeder for buying peace while resources are scarce, `Wildlife Diversion` scales that into a durable
steel feeder network, and `Ecological Stabilization` tunes the long-term ecology.

The steel feeder is crafted from a wooden feeder plus steel plates rather than from a steel chest, so
upgrading salvages the existing feeder instead of discarding it. Feeders are deliberately poor
containers — 1 and 2 slots against a steel chest's 48 — so they cannot be misused as cheap storage no
matter how affordable the upgrade becomes.

A stocked steel feeder counts for more than a stocked wooden one (18 against 12, capped in total by
`max_stocked_feeder_bonus = 36`), so the upgrade buys stronger diversion rather than only a larger nut
buffer. Three stocked wooden feeders or two steel ones reach the cap. That credit applies to squirrel
unrest, trust, and habitat pressure — not to forest health.

### Forest Surveying

Unlocks:

- `Forest Survey Station`
- exact survey readouts
- readable station footprint and survey UI

### Wildlife Relocation

Unlocks:

- relocation of a selected squirrel into a healthier forest

### Ecological Stabilization

Unlocks or improves:

- automated nut harvesting
- stronger nut-tree pollution absorption
- stronger peace-zone effects
- better feeder preference

### Tips And Tricks

Research should unlock squirrel facts over time.

They should explain:

- squirrels are part of Nauvis' ecosystem
- biters prey on squirrels
- feeders calm and divert squirrels
- deforestation and pollution raise unrest
- destroyed forests can stop squirrel respawn and push biters toward player infrastructure
- violence raises irreversible squirrel evolution
- late-game sabotage is best suppressed through ecology, not force

## Progression

### Early Game

- squirrels appear as harmless wildlife
- early deforestation triggers first nuisance
- the player learns that squirrels are not enemies

### Mid Game

- theft and belt nuisance become real logistics problems
- feeders, restoration, and survey tools become core management systems
- violent players begin unlocking long-term escalation risk

### Late Game

- relocation, steel feeders, and better forestry tools scale coexistence
- militarized runs unlock infestation and stronger sabotage
- healthy forests create local peace zones
- rocket launch ends the scenario and evaluates stewardship

## Ending

The scenario ends when the player launches a rocket.

Reasoning:

- rocket launch is the clearest vanilla end trigger
- the squirrel scenario should conclude on Nauvis
- there is no strong squirrel-specific post-Nauvis design

At rocket launch, the scenario should:

- evaluate industrial success
- evaluate ecological stewardship
- summarize how responsibly the player industrialized Nauvis

### Scoring

Candidate score inputs:

- felled trees versus planted trees
- squirrel deaths caused by the player
- pollution trend over time
- land sealed by machines or paving
- machine footprint in ecologically sensitive areas
- squirrel population health and persistence
- sanctuary and peace-zone stability

Design rule:

- the score must reflect long-term stewardship, not just the final map snapshot

## Nauvis Truce Victory

This is the intended long-term ending, planned after v1 because it depends on peace zones. In v1, the
rocket launch ends the scenario with the ecological evaluation from [Ending](#ending).

On rocket launch, award `Nauvis Truce Victory` only if the player proved that the factory, the forest, and nearby hostile life can exist in sustained regional truce.

Recommended initial thresholds:

- launch `1` rocket
- maintain `4` active peace zones for `25` consecutive minutes
- at least `2` of those peace zones must border enemy territory or lie within `3` chunks of a live biter nest
- maintain global average `Squirrel Trust >= 75` across inhabited forest regions for `25` consecutive minutes
- maintain global average `Squirrel Unrest <= 20` across inhabited forest regions for `25` consecutive minutes
- cause `no squirrel deaths` during the final `25` minute validation window
- receive no successful biter attack on the main factory area during that same window

Shared definitions:

- `Healthy Sanctuary Region`:
  - `Forest Health >= 75`
  - `Squirrel Trust >= 70`
  - `Squirrel Unrest <= 25`
  - at least `20` mature trees
  - at least `8` nut trees
  - at least `1` stocked feeder in or adjacent to the region
- `Active Peace Zone`:
  - a healthy sanctuary where local ecology is currently suppressing nearby biter aggression
- `No Squirrel Deaths`:
  - zero player-caused squirrel deaths during the validation window

Ending presentation:

- squirrels gather in restored groves
- forests appear calm
- nearby biters in peace zones stand down unless attacked
- the game presents a distinct squirrel-themed ending message

## Balancing Targets

- squirrels should feel alive without saturating the whole map
- nuisance should force adaptation without feeling arbitrary
- losses should be painful but usually recoverable
- feeders should be cheaper than enduring constant disruption
- reforestation should be slow but meaningful
- peaceful and militarized runs should feel materially different
- late-game squirrel disruption must still matter in large factories

## MVP Scope

First playable version should include:

- visible squirrels in forests
- squirrel neutrality toward turrets
- belt sitting
- belt theft
- chest theft at higher pressure
- visible forest stashes
- feeders
- nut trees and nuts
- minimal squirrel misplanting
- nut-throw retaliation after rough handling
- squirrel death messaging and biter revenge waves
- unrest and trust logic tied to deforestation and feeding
- readable player feedback for forest state
- machine infestation
- squirrel-evolution-driven sabotage
- final rocket-launch scoring presentation

Out of scope for v1:

- trains, wagons, and rail stations: squirrels target only belts and chests

Deferred from MVP:

- population growth and colony scaling
- advanced desirability tuning
- natural spreading of nut trees by healthy colonies

After v1, not fully settled:

- peace zones, kept local and conservative because they are easy to overtune
- `Nauvis Truce Victory` as the best ending, based on peace zones
- stronger biter passivity inside peace zones
- relocation drones
- range upgrades for the survey station, at an extra power cost
- cable chewing on power poles at the forest edge, only if machine infestation is not enough
- squirrel beacons for relocation, only if tests prove that they cannot trap squirrels in loops
- multiplayer support
- dangers for squirrels near trains
- chest reordering at extreme collapse

## Open Questions

Open design questions are in the milestone issue that they block, under the epic [#44](https://github.com/yulivee/SquirrelTrouble/issues/44). Settled answers that
are not fully built yet are in [QUESTIONS.md](QUESTIONS.md).

## Tone And Presentation

The scenario should feel affectionate, mischievous, and slightly tragic when mistreated.

Desired player emotions:

- delight on first seeing squirrels
- annoyance when they disrupt logistics
- guilt when violence backfires
- dread when an evolved population wakes back up after fresh habitat damage
- satisfaction when factory and forest finally coexist

This roadmap is the baseline document for future extension.
