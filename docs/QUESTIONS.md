# Squirrel Trouble Open Questions

This is the only list of open design questions. When an answer is final, move it into [Roadmap.md](Roadmap.md) and
delete the question here. Checked questions are settled, but the roadmap does not contain their full answer yet, and the mod does not
fully do what they say.

How to use it:

- Leave a checkbox unchecked while the answer is still uncertain, even if you wrote draft notes.
- Check the box only when your answer is final enough that I should treat it as decided in future turns.
- Write your answer directly after the `Answer:` line for each question.
- I will treat checked questions as settled and skip them in later review passes.

---

## 2. Squirrel Spawning and Population

- [x] What exact conditions allow squirrels to spawn in a region?
  Answer: sufficient tree density, low recent violence, and a minimum habitat score. If all trees are lost and all squirrels are dead the player should loose the game. Purging trees and squirrels should not be encouraged.
  Why this matters: spawn logic determines whether squirrels feel natural or arbitrary.

- [x] How quickly should squirrel populations decline after habitat collapse?
  Answer: moderate decline, with unrest rising before the population fully disappears.
  Why this matters: the scenario is more interesting if destruction creates nuisance before extinction.

---

## 3. Nut Trees, Nuts, and Forest Recovery

- [x] Should planted nut trees require specific terrain or spacing rules?
  Answer: simple placement rules in v1, with room for refinement later. We should probably influence the world generator to create a minimum of forest area or the scenario might become unreasonably hard.
  Why this matters: complex placement can add realism but also friction.

- [x] Should healthy squirrel colonies also help spread nut trees automatically?
  Answer: yes, but only as a later system after core planting and growth work.
  Why this matters: this affects roadmap scope and late-game fantasy.

---

## 4. Feeder and Stash Systems

- [x] How quickly do squirrels consume nuts from a feeder?
  Answer: consumption rate scales with local squirrel population and unrest.
  Why this matters: this controls the cost of peace.

- [x] Can the player destroy or move a forest stash?
  Answer: a stash functions like a chest. only squirrels can put stuff into it. players can only retrieve items from stashes. if a stash is emptied, it despawns. stashes cannot be picked up and placed into inventory. Stashes cannot be destroyed while items are inside.
  Why this matters: determines whether stashes feel ecological or just like containers.

---

## 5. Squirrel Actions and Escalation

- [x] Which logistics entities can squirrels target in MVP?
  Answer: all types of belts and chests. they switch throught splitters like all items on a belt. When the belt ends (e.g. in a smelter) they drop of the belt on the next available ground space
  Why this matters: target scope is the biggest driver of nuisance complexity.

- [x] How large can a chest theft be?
  Answer: a small stack, scaled by habitat pressure.
  Why this matters: chest theft can become much more disruptive than belt theft.

---

## 6. Player Interaction, Damage, and Violence

- [x] How much damage should a nut throw deal to the engineer?
  Answer: minor chip damage that is funny at first and dangerous only if repeated. It should not kill the engineer, just if he really deliberately mows through the squirrels intentionally and hordes of squirrels start throwing. In that case, he probably deserves it. Nut damage should not immediately disappear if he gets his first armor. This probably needs balancing (nut damage vs. armor) and an extended discussion.
  Why this matters: sets the tone for “agitated” squirrels.

- [x] Should nut throws have a cooldown per squirrel?
  Answer: yes, a short one.
  Why this matters: prevents accidental instant death from walking through a dense group.

- [x] Should accidental kills from trains or vehicles trigger full mourning retaliation?
  Answer: yes, if player-owned. It should be visible where and why it happens (e.g. a temporary marker on the map and a message "a squirrel was overrun by a train/tank") so the player gets an idea where he has to act (e.g. build walls around rails).
  Why this matters: determines whether transport infrastructure near forests has moral risk.

---

## 7. Biter Interaction and Peace Zones

- [x] What is the MVP effect of a peace zone?
  Answer: reduced local biter attack interest and reduced expansion pressure near sanctuary regions.
  Why this matters: peace zones are already part of the default endgame, so they need a concrete first version.

- [x] How should a “successful biter attack on the main factory area” be defined for `Nauvis Truce Victory`?
  Answer: any enemy damage dealt to designated factory structures inside a player-defined or system-defined core area.
  Why this matters: the current victory condition depends on this but the term is not defined.

- [x] How should “main factory area” be defined?
  Answer: a system-defined area around the player’s primary production hub, or a player-placed marker in later versions.
  Why this matters: `Nauvis Truce Victory` cannot be implemented without this.

- [x] Should a peace zone require nearby live biter nests to matter, or can it exist without nearby enemies?
  Answer: it can exist without nearby enemies, but it is only strategically meaningful when biters are nearby.
  Why this matters: affects both simulation and victory checking.

---

## 10. Victory Conditions and Scenario Structure

- [x] Should the scenario continue in freeplay after victory?
  Answer: yes.
  Why this matters: affects end-state handling and post-victory UX.

---

## 13. Scenario Setup and World Generation

- [x] Should the scenario use custom map generation settings to guarantee a forest-heavy start?
  Answer: yes. A player should meet a squirrel early after game start.
  Why this matters: the squirrel fantasy and early mechanics depend on meaningful forests near spawn.

- [x] Should nut trees appear only in forests, or can they also appear in isolated patches outside dense forest?
  Answer: mostly in forests, with occasional smaller patches.
  Why this matters: changes exploration incentives and habitat restoration patterns.

---

## 14. Failure States and Recovery

- [x] Can the player permanently fail the scenario by over-clearing forests or killing too many squirrels?
  Answer: yes; but the player needs to be discouraged by the biter waves to kill squirrels. And it should be hard to achieve perma fail (e.g. wenn nut tree density drops below a certain threshold, ramp up squirrel spawn probabilities so they don't die out that easily)
  Why this matters: this determines whether the scenario is forgiving, restart-heavy, or recoverable.

- [x] Should very low trust or very high unrest create a temporary crisis state beyond normal nuisance?
  Answer: yes, but only as escalation, not as an instant fail condition.
  Why this matters: this could become an important milestone between normal play and endgame stability.

- [x] Should there be any explicit “ecological collapse” warning before the player enters an unrecoverable-feeling state?
  Answer: yes.
  Why this matters: strong warning improves fairness and teaches the system.

---

## 15. Multiplayer and Technical Boundaries

- [x] Is multiplayer support required for the first playable version?
  Answer: no, single-player first in v1. This scenario is intended to be a personal birthday present experienced by the person who receives it.
  Why this matters: multiplayer-safe scripting, synchronization, and per-player squirrel simulation increase scope.

- [x] If multiplayer is supported later, should ecology values and victory be tracked per force, per player, or globally per surface?
  Answer: globally per surface.
  Why this matters: determines how shared progress and griefing prevention work.

- [x] Should the scenario explicitly ignore or disable Space Age-specific content if that expansion is installed?
  Answer: If space age is installed all scenario content happens on Nauvis. I don't want to disable Space Age content. As gameplay continues, the player might leave his squirrely planted with the rocket and thats fine. It should be recommended to not play it in space age.
  Why this matters: avoids accidental scope creep and rules confusion.

---

## 16. Onboarding and Presentation

- [x] Should the scenario open with a scripted introduction explaining squirrels, or should discovery be mostly organic?
  Answer: organic discovery. We might spawn a squirrel near player spawn so he definitely meets one early on. But not Scenario framing, scenario should be emergent
  Why this matters: scenarios benefit from framing, but overexplaining can weaken the surprise.

- [x] Should the player get explicit warnings the first time they trigger each escalation tier?
  Answer: yes, lightweight one-time warnings.
  Why this matters: teaches cause and effect without requiring external documentation.

- [x] Should the scenario include a quest-like objective log for squirrel goals, or keep objectives mostly implicit until research/endgame?
  Answer: keep objectices mostly implicit.
  Why this matters: affects how scenario-like versus sandbox-like the experience feels.

---

## 18. Save Compatibility, Tuning, and Testing

- [x] Do you want to preserve save compatibility across early development versions, or can breaking changes be acceptable until a later milestone?
  Answer: breaking changes are acceptable during early prototyping.
  Why this matters: save migration requirements can significantly slow iteration.

- [x] Should the first roadmap include lightweight telemetry or logging for squirrel actions and ecology values?
  Answer: yes, at least in debug mode.
  Why this matters: the system has many hidden values, so balancing will benefit from observability.

- [x] Should there be scenario settings for tuning squirrel intensity, or should the first version be fixed-balance only?
  Answer: fixed-balance first, optional tuning later.
  Why this matters: settings increase flexibility, but also increase testing scope.

---

## 20. World, Surface, and Save Entry Assumptions

- [x] Should the scenario support only newly started games, or also retrofitting into existing saves?
  Answer: newly started scenario games only.
  Why this matters: world generation, nut-tree placement, and region initialization are much simpler on fresh starts.

- [x] Should all squirrel systems operate only on Nauvis, or on every surface if additional surfaces somehow exist?
  Answer: Nauvis only.
  Why this matters: keeps the scenario aligned with the spec and prevents accidental multi-surface scope creep.

---

## 21. Ecology Attribution and Edge Cases

- [x] Does habitat loss caused by biters, fire, or other non-player sources raise unrest the same way as player-caused deforestation?
  Answer: it should hurt habitat and raise unrest, but should not penalize trust compared to player-caused loss.
  Why this matters: the ecology system should distinguish damage from blame.

- [x] Does pollution from remote outposts affect only their local forest regions, or should there be any global ecology pressure?
  Answer: local first, with global summaries only for advanced endgame scoring.
  Why this matters: local-only systems are easier to reason about and implement.

- [x] Should an empty or destroyed feeder immediately change squirrel behavior, or should feeders have a grace period before squirrels react?
  Answer: short grace period.
  Why this matters: prevents overreactive oscillation and makes the system easier to automate.

---

## 22. Open Questions By Milestone

### Milestone 6.6

- [ ] What should the relocation interaction actually be: instant click relocation, lure-based diversion, engineer capture and release, or something else?
  Answer:
  Why this matters: current relocation is technically functional but failed playtest as a game mechanic. It reads like low-friction squirrel deletion rather than cumbersome wildlife control, and the final interaction needs to preserve nuisance and readability.

### Milestone 7

- [ ] How often should visible biter-on-squirrel predation happen when the player is nearby?
  Answer:
  Why this matters: Milestone 7 depends on the food chain being visible enough to teach the ecology, but not so common that squirrel presence feels unstable or slapstick.

- [ ] How quickly should squirrels lost to natural predation be replaced, and does replacement need to happen in the same region or just any viable nearby forest?
  Answer:
  Why this matters: the roadmap assumes natural predation will not destabilize the scenario, but the refill rule is not actually pinned down.

- [ ] What exactly counts as a minimum viable forest for squirrel respawn after colony collapse?
  Answer:
  Why this matters: the respawn signal and the recovery path both depend on this definition.

- [ ] What exact player-facing signal should indicate that a region has fallen below squirrel-respawn viability?
  Answer:
  Why this matters: the roadmap depends on “minimum viable forest” and colony collapse, but the player needs to understand when a forest stopped being able to support squirrels.

- [ ] How should the player be told that squirrel collapse is increasing nearby biter pressure?
  Answer:
  Why this matters: without this feedback, more biter attacks look random, and restoring the forest does not look like the answer.

- [ ] How should homeless squirrels behave before they successfully join a new colony?
  Answer:
  Why this matters: colony collapse, stash behavior, retreat logic, and infrastructure aggression all depend on whether homeless squirrels become feral, temporary raiders, or something in between.

- [ ] What are the exact rules for home-colony reassignment after habitat collapse or restoration?
  Answer:
  Why this matters: relocation, restored forests, and late-game ecosystem recovery all depend on predictable rules for when squirrels adopt a new home.

### Milestone 8

- [ ] Should MVP ship only machine infestation as the evolved sabotage layer, or must at least one additional sabotage behavior ship as well?
  Answer:
  Why this matters: Milestone 8 currently allows “additional sabotage if infestation is insufficient,” but that threshold is still a design judgment rather than a settled requirement.

- [ ] Which deeper sabotage should ship first after infestation, if any?
  Answer:
  Why this matters: it decides what Milestone 8 builds if infestation alone is not enough.

- [ ] How should `Squirrel Evolution` be shown to the player: exact number, broad warning band, or only through late-game survey messaging?
  Answer:
  Why this matters: the roadmap expects military escalation to be understandable, but the feedback surface for global evolution is not yet decided.

### Milestone 9

- [ ] What outcome bands should the rocket-launch ecological summary use besides full success?
  Answer:
  Why this matters: Milestone 9 needs ending messaging that explains more than just perfect victory; otherwise ecological failure will not read clearly.

- [ ] What exact score categories and weights should the rocket-launch ecological summary use?
  Answer:
  Why this matters: the milestone plan already calls this out as a non-coding TODO, but it should also exist as an explicit unanswered design question so it does not get lost.
