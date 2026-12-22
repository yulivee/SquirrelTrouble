# Wayfinder map draft: playtest 2026-12-18 fix plan

Draft of the `wayfinder:map` issue and its child tickets. Created on GitHub once confirmed.

## Map issue

**Title:** Fix plan for the December 2026 playtest findings

### Destination

Every finding from the December playtest (F1–F16, see `planning/notes/playtest-2026-12-18.md`) and the seven open July triage items is classified, decided, and grouped into ordered implementation batches. Each batch exists as a `ready-for-agent` or `ready-for-human` issue. The map plans; it does not implement.

### Notes

- Domain language: `GLOSSARY.md` (Skittishness, Shy distance).
- The playtest ran on the June build (Factorio 2.0.76) without the July triage fixes. Every bug finding needs a check on the current build before it is planned.
- Batch order: retest, then bugs, then design changes, then balance, then features.
- Grilling tickets use the `grilling` and `domain-modeling` skills.

### Decisions so far

Settled during charting (no tickets):

- Destination: a fix plan, not execution.
- The seven open July items join this map: collision (#7), research icons (#8), one-hit harvest (#10), feeder range part 2 (#11), Stash Locator (#12), survey modules (#13), milestone 6.5.
- F8: the nut tree keeps 4 wood (vanilla parity). Closed.
- F2 becomes shy squirrels: they keep their shy distance and flee before contact. Stepping on a squirrel no longer costs standing; only damage counts as rough handling.
- F14: a click on anything else, or on empty ground, ends the 60 s selection hold.

### Not yet specified

- Skittishness: falls over time as squirrels get used to the factory; quiet modern machines and green tech speed it up; squirrels flee visibly early on. Depends on shy squirrels.
- The engineer protecting machines by being present: follows from shy squirrels, details unclear.
- The final batch issues (`ready-for-*`), once the tickets below are resolved.

### Out of scope

- Nuclear reactor mutation (half the squirrels die, half mutate and tear the reactor down).

## Child tickets

| # | Title | Type | Blocked by |
|---|---|---|---|
| T1 | How do we retest the eight fixed findings? | grilling | – |
| T2 | Reproduce theft despite filled feeders on the current build | task (AFK) | – |
| T3 | Should the game tell the player why a squirrel steals despite feeders? | grilling | T2 |
| T4 | What nut growth times and growth display do we want? | grilling | – |
| T5 | How do shy squirrels behave in detail? | prototype | – |
| T6 | Does one-hit harvest stay, change, or move into milestone 6.5? | grilling | T1 |
| T7 | How do placed feeders show their range? | grilling | T1 |
| T8 | Where do milestone 6.5, Stash Locator and survey modules go in the feature batch? | grilling | T4, T6 |
| T9 | Cut the batch plan into ready-for-* issues | task (HITL) | T1–T8 |

### Ticket questions

- **T1:** Eight findings were fixed after the June build: F3, F5, F6, F7, F10, F11, F12 (part 1), F16. How do we confirm them on the current build: one combined checklist in `manual testing/`, automated tests, or both? Which ones still reproduce?
- **T2:** F13: squirrels stole from belts although feeders were filled. The July feeder scoring rework (`be00e16`, `119c73a`, `d44c0a6`) may have fixed it. Write a runtime test that places a filled feeder near a belt and checks for theft. Record red or green and the cause.
- **T3:** If T2 finds a valid reason (belt outside feeder range, feeder empty for that squirrel), does the player get a visible explanation, and in which form?
- **T4:** A sapling takes 12 min to grow, a picked tree regrows in 5 min, and no progress is shown (F15). Pick target times and decide whether and how growth progress becomes visible.
- **T5:** Shy distance value, flee trigger, what happens in tight spaces and on belts, and how collision (#7) interacts. Build a rough prototype to judge the feel in game.
- **T6:** F11 / July #10: one hit harvests the whole tree. Retest results from T1 decide whether it is still a problem; then keep, change, or fold into automated harvesting (6.5, F9).
- **T7:** F12 / July #11 part 2: a placed feeder shows no range. Pick the display (on hover, on selection, always while holding a feeder).
- **T8:** Order and scope of the feature batch: milestone 6.5 (F9), Stash Locator (F4, #12), survey modules (#13), research icons (F1, #8).
- **T9:** Turn all decisions into ordered implementation issues with triage labels.
