# Milestone 6 Manual Playtest

- Default start: use a clean checkpoint with a forest-edge hotspot, `Wildlife Diversion`, `Wildlife Relocation`, and `Ecological Stabilization` researched, one powered `Forest Survey Station`, and both feeder tiers available.
- Recommended checkpoint save: `m6-mitigation-feedback` after damaging one forest edge, stocking one wooden feeder, and leaving one nearby healthier forest patch intact for relocation targets.
- Scope: survey-station readability, selected-squirrel relocation affordances, steel-feeder upgrade readability, accidental-kill escalation clarity, and hotspot stabilization without lethal control.
- Automated coverage already exists for: relocation destination selection, relocation destination preview on the selected squirrel panel, relocation incident destination metrics, retaliation attribution, revenge-wave launch bounds, feeder stocking effects, and steel-feeder capacity.

## Survey And Selection Readability

Preconditions:
- Keep one powered `Forest Survey Station` near the hotspot.
- Keep at least one visible squirrel near belts or feeders.

Checklist:
- [ ] The station panel is easy to read, and it is clear which value needs attention.
- [ ] The squirrel panel makes clear what the squirrel is doing, whether it can be relocated, and which key does it.
- [ ] A hurt squirrel's health bar is easy to see.
- [ ] A calm squirrel near a forest edge looks calm, with long pauses instead of frantic movement.
- [ ] A squirrel on a belt looks like it sits there.

Pass condition:
- A player can tell what the selected squirrel is experiencing and whether nonlethal relocation is currently possible.

## Relocation Feedback

Preconditions:
- Research `Wildlife Relocation`.
- Keep one visible squirrel selected near a damaged hotspot.
- Keep a healthier forest patch nearby.

Checklist:
- [ ] After `ALT+R`, it is clear that the squirrel moved to another forest and was not deleted.
- [ ] The `Relocated squirrel` pin is easy to find, and its label explains where the squirrel went.
- [ ] Relocation feels like wildlife management, not like an easy way to remove squirrels.

Pass condition:
- Relocation reads as deliberate transfer into healthier habitat, not disappearance.

## Steel Feeder Upgrade

Preconditions:
- Research `Wildlife Diversion`, which now unlocks the steel feeder.
- Place one wooden feeder and one steel feeder at comparable factory-edge pressure points.

Checklist:
- [ ] The steel feeder feels affordable at the point where it unlocks.
- [ ] The steel feeder's sprite and icon read as a sturdier tier, not as a second wooden feeder.
- [ ] The feeder range overlay is readable and helps you place feeders along a belt.
- [ ] The upgrade feels worth it: the steel feeder needs less attention than the wooden one.

Pass condition:
- The steel feeder feels like a scaled-up mitigation tool with better uptime, not a different mechanic.

## Accidental Kill And Stabilization Flow

Preconditions:
- Keep one visible squirrel near a worked factory edge.
- Keep a nearby biter nest scouted if possible.

Checklist:
- [ ] When you hurt a squirrel, you hear an angry squeak, and the warning tells you what you did wrong.
- [ ] After a squirrel's death, the death-site tag, the revenge-source alert, and the revenge wave make the cause clear.
- [ ] A troubled hotspot can be calmed with feeders, relocation, and new trees, and this feels better than killing more squirrels.

Pass condition:
- One accidental death is painful but survivable, the escalation source is readable, and nonlethal stabilization remains the intended answer.
