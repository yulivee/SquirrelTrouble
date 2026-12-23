# Squirrel Trouble Settled Questions

These design decisions are settled, but the mod does not fully do what they say, or nobody has checked it
yet. When the mod does what an answer says, or [Roadmap.md](Roadmap.md) contains it, delete the question here.

Open design questions are in the milestone issue that they block, under the epic [#44](https://github.com/yulivee/SquirrelTrouble/issues/44).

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
