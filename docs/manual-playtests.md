# Manual Playtest Guide

A manual playtest is the last resort. An item belongs in a playtest only if a human must judge it: looks, readability, feel, fairness, or clarity. If a runtime test can check it, write the test and leave the item out.

## Check every item

Apply these steps to each item before you add it or keep it:

1. Search `squirrel_madness/tests/` for the behavior. If a test covers it, leave the item out.
2. If a runtime test could cover it, write that test and leave the item out. Recipes, costs, unlocks, counts, timers, state changes, messages, and the presence of an overlay or sprite variant can all be tested.
3. Otherwise, name what the human judges. If you cannot name it, the item is a missing test.

| Fact: write a test | Judgment: playtest item |
| --- | --- |
| The feeder costs 1 wood and 1 iron plate. | The feeder feels affordable in the early game. |
| The overlay has the protection radius. | The overlay is readable on grass and in forest. |
| A squirrel retreats to a stash after a theft. | It is clear to the player where the loot went. |

The playtest is ready when every item passes step 3.

## Write the document

- Write a playtest only for behavior that is already in the mod. Read the implementation first; the roadmap also describes parts that are not built yet.
- Keep one file per milestone in `manual testing/`. If no item is left for a milestone, it needs no file.
- Write one observation per checkbox, in the words of a player: "the squirrel is easy to track", not "the render object updates".
- Set new and changed items to `[ ]`. Only a person who played the build marks an item `[X]`.
- Start from a checkpoint save or a setup shortcut, so that the tester does not need a full run.
- List known limitations that must not fail the milestone.
- If the playtest is a hard stop for the next milestone, add a `Current Status` section with what passed, what failed, and what to test next.

## Template

```md
# Milestone N: Short Name

- Default start: ...
- Recommended checkpoint save: ...
- Scope: ...

## Scenario Name

Preconditions:
- ...

Setup shortcuts:
- Optional `/c` commands or editor steps.

Checklist:
- [ ] What the tester judges.

Pass condition:
- What the tester must notice for this to be good enough.
```
