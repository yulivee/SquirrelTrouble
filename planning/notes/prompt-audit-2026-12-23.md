# Prompt audit for Claude Opus 5.6, 2026-12-23

Project root: `/mnt/c/Code/SquirrelTrouble`, branch `docs/lua-rules`.

**Status:** all edits except F11 are applied, and so are the points about `docs/git.md`, `README.md`, and `skill-creator/SKILL.md:122`. `find-docs` stays unchanged. The line numbers below are from before the edits.

## Assumptions

- **Scope:** the instruction files in this repository: `AGENTS.md`, `docs/`, the `todo.md` notes, and the two skills in `.claude/skills/`. `README.md` was only checked where it disagrees with `AGENTS.md`.
- **Target model:** Claude Opus 5.6, as requested. It also applies to the prompt in `improve_description.py`, which takes its model from the caller.
- **Not audited:** the user-level files in `~/.claude/` (`CLAUDE.md`, `rules/`, personal skills). They are outside the repository and the request did not name them. `~/.claude/CLAUDE.md` loads in every session and has reply-style rules, which this audit has specific checks for on Opus 5.6. To include it, name the file in the request.
- **Not audited:** plugin skills, the auto-memory folder of Claude Code (outside the repository), `planning/notes/playtest-2026-12-18.md` (a dated snapshot), `.factorio-test/mods/squirrel_madness` (a symbolic link), and the playtest checklists, which are for people.
- .env files, credential files, private keys, and a coding agent's settings and MCP files are outside this audit, so a prompt or model ID kept in one may not have been checked.
- Deviation: before the audit rules were fully read, the inventory step printed `~/.claude/settings.json`, `.claude/settings.local.json`, and some personal skills. They showed no credentials, and no finding uses them.
- No other AI provider is used in the repository.

## Summary

The outdated text is in two places:

1. The three `todo.md` notes point to a file that no longer exists, to line numbers that have moved, and to an "upcoming" extraction that is finished. An agent that works from them starts in the wrong place.
2. `skill-creator`, a copy from upstream, tells the model to think longer, writes one step in capitals, and gives a word range that breaks its own character limit.

`AGENTS.md` needs no edit, and the only edit in `docs/` is one opening sentence (F5).

| Group | Findings with an edit | Flags |
| --- | --- | --- |
| 1. Dated prompt text | 8 | 1 |
| 2. Configuration files | 4 | 3 |
| 3. Tool descriptions | not applicable | |
| 4. Request code | 0 | 0 |

This audit did not run your code or prompts, so it has not measured what any change does on your project. Test each change before you rely on it.

## Findings with an edit

F6 to F12 change skills copied from upstream. An update from upstream overwrites such edits, and the files then no longer match the hashes in `skills-lock.json`. If you do not want to maintain a changed copy, skip these seven.

| ID | Location | Evidence | Pattern | Why | Confidence | Action |
| --- | --- | --- | --- | --- | --- | --- |
| F1 | `squirrel_madness/scripts/debug/todo.md:17-19` | "Move `find_squirrel_at_position` into `scripts/squirrels.lua`" | 2, volatile specifics | The file does not exist. The module is `scripts/squirrels/module.lua`. | High | rewrite |
| F2 | `incidents/todo.md:10`, `retaliation/todo.md:10` | "This applies to the upcoming `debug/` extraction as well." | 2, volatile specifics | `scripts/debug/module.lua` exists, so the extraction is done. | High | remove |
| F3 | `debug/todo.md:13,23,25,30,37,42`; `incidents/todo.md:3,13,14,18`; `retaliation/todo.md:15,16,20,27` | for example "`scripts/debug/module.lua` (504 lines)", "`scripts/debug/module.lua:413`" | 2, volatile specifics | The file has 465 lines and the place is line 380. Most of the other line numbers and sizes are wrong too. Function names stay correct when code moves. | High | rewrite |
| F6 | `skill-creator/SKILL.md:306` | "we are trying to create billions a year in economic value here! [...] take your time and really mull things over" | 1b, Reasoning scaffolds; Boosters | Thinking is always on in Opus 5.6, and the effort setting controls it. | High | remove |
| F4 | line 9 of all three `todo.md` files | "All cross-module requires MUST be top-level" | 1a, Boosters | The reason is on the next line, so the capitals add nothing. | Medium | rewrite |
| F5 | `docs/lua-guidelines.md:3` | "These rules capture hard-won lessons [...] Follow them exactly" | 1a, Boosters; 2, history | The file also has preferences ("Prefer event-driven bookkeeping"). "Exactly" makes a literal model treat them like crash rules. The reason stays. | Medium | rewrite |
| F7 | `skill-creator/SKILL.md:451` | "GENERATE THE EVAL VIEWER *BEFORE* evaluating inputs yourself" | 1a, Boosters | The capitals are not needed. The new text keeps the rule that the user sees the examples before the skill is revised, and it fits Step 4, which grades first. | Medium | rewrite |
| F8 | `skill-creator/scripts/improve_description.py:132` | "not be more than about 100-200 words, even if that comes at the cost of accuracy. There is a hard limit of 1024 characters" | 1b, word caps | 200 English words are about 1,200 characters, so the upper end breaks the real limit. The code already asks again when the limit is passed. | Medium | rewrite |
| F9 | `skill-creator/references/schemas.md:228` | `"executor_model": "claude-sonnet-4-20250514"` | 2, pinned model names | An old model ID in an example can be copied into results. | Medium | rewrite |
| F10 | `skill-creator/agents/grader.md:220` | "**Be thorough**" | 1a, Boosters | The useful part is the check that follows it. | Medium | rewrite |
| F11 | `find-docs/SKILL.md:49` | "You MUST call `library` first [...] UNLESS the user explicitly provides a library ID" | 1a, Boosters | `docs/lua-guidelines.md` already gives an ID, but not "the user". A literal reading adds a needless lookup. | Medium | rewrite |
| F12 | `skill-creator/agents/comparator.md:65-66` | "Calculate dimension totals", "Calculate overall score" | 1b, arithmetic rubrics | Arithmetic is more reliable in a script. The result format stays the same. | Medium | rewrite |

If reasoning looks shallow after F4, F5, F6, F7, F10, or F11, raise the effort setting of the agent instead of adding text back.

## Flags, no edit proposed

| Location | Point | What to decide |
| --- | --- | --- |
| `find-docs/SKILL.md:51` against `:124` and `:165` | "Do not run these commands more than 3 times per question", but also one `docs` command for each concept. A question with three concepts needs four commands. | Which rule wins. The audit does not change limits. A possible text: "Try at most 3 times for each concept." |
| `docs/git.md:34` | "The shell is always at the repository root." Claude Code keeps the folder of an earlier `cd` inside the repository, so this is not always true. The repository cannot confirm it. | Possible text: "Run git commands from the repository root, without a `cd` prefix." |
| `README.md:27` and `:92` | The README says that the repository includes `.vscode/settings.json`. `AGENTS.md:19` and `.gitignore` say that it is personal and ignored. | Correct the README: copy `.vscode/settings.json.example`. |
| `skill-creator/SKILL.md:122` | An example teaches "ALWAYS use this exact template", while line 302 calls capitals a warning sign. | Low confidence. Leave it or report it upstream. |

## Checked and kept

- The stop rule for milestones (`AGENTS.md:24`) and "ask before you publish" (`docs/release-checklist.md:22`) name exact actions.
- The prohibitions in `docs/git.md` and `docs/lua-guidelines.md` guard real failures. Rules that appear twice in `docs/git.md` agree with each other.
- The API notes such as "`neighbours` is gone" stay, because a model can still know the old API.
- The style lists in `docs/factorio-art-style-reference.md` name the exact looks to avoid.
- The strongly worded `find-docs` description decides when the skill starts, so its urgency is useful.
- `docs/Roadmap.md` and `docs/QUESTIONS.md` describe the design and give no dated instructions.
- `docs/adr/`, `squirrel_madness/migrations/`, and `squirrel_madness/changelog.txt` do not exist yet. The rules that name them stay, because each one is created on first use.
- All relative links in `AGENTS.md` resolve, and its `npm` commands exist.

## Paths not checked

The audit does not open absolute or network paths: the Factorio install paths in `docs/lua-guidelines.md`, `/tmp/commit_msg.txt` in `docs/git.md`, and all web addresses in `AGENTS.md` and `docs/` (GitHub, the Factorio API docs, the wiki, and the mod portal).

## How to test

- F1 to F3: open the named files and functions.
- F4 and F5: give an agent a small Lua task that needs a new module, and check that it still puts `require` at the top.
- F6 to F12: run each skill once on a real task before and after the change.

## Proposed diff

One block for each finding, to be applied in order.

### F1

```diff
--- a/squirrel_madness/scripts/debug/todo.md
+++ b/squirrel_madness/scripts/debug/todo.md
@@ -16,5 +16,5 @@
 
-### 3. Move `find_squirrel_at_position` into `scripts/squirrels.lua`
-- **Where:** Injected dep used at `scripts/debug/module.lua:401`; defined as a local in `scripts/runtime.lua:255` and passed via deps at `runtime.lua:339`
-- **Action:** Expose `find_squirrel_at_position` as a public function from `scripts/squirrels.lua`, then remove the `deps` parameter from `module.install` and replace `deps.find_squirrel_at_position(...)` with a direct call.
+### 3. Move `find_squirrel_at_position` into `scripts/squirrels/module.lua`
+- **Where:** Injected dep used by `debug_handle_player_step` in `scripts/debug/module.lua`; local function in `scripts/runtime.lua`
+- **Action:** Expose `find_squirrel_at_position` as a public function from `scripts/squirrels/module.lua`, then remove the `deps` parameter from `module.install` and replace `deps.find_squirrel_at_position(...)` with a direct call.
 - **Why:** The dep-injection seam exists only because the function was private in `runtime.lua`; making it public on `squirrels` (which already owns squirrel entity queries) removes a one-off injection pattern that has no other callers.
```

### F2

```diff
--- a/squirrel_madness/scripts/incidents/todo.md
+++ b/squirrel_madness/scripts/incidents/todo.md
@@ -9,3 +9,3 @@
 - **Action:** All cross-module requires MUST be top-level (file head), never inside function bodies. If a cycle would form, restructure ownership (move the called function into the caller's module) rather than using a lazy require.
-- **Why:** Factorio crashes on the first invocation of a function that contains an inline `require()` with "Require can't be used outside of control.lua parsing." This applies to the upcoming `debug/` extraction as well.
+- **Why:** Factorio crashes on the first invocation of a function that contains an inline `require()` with "Require can't be used outside of control.lua parsing."
 
--- a/squirrel_madness/scripts/retaliation/todo.md
+++ b/squirrel_madness/scripts/retaliation/todo.md
@@ -9,3 +9,3 @@
 - **Action:** All cross-module requires MUST be top-level (file head), never inside function bodies. If a cycle would form, restructure ownership (move the called function into the caller's module) rather than using a lazy require.
-- **Why:** Factorio crashes on the first invocation of a function that contains an inline `require()` with "Require can't be used outside of control.lua parsing." This applies to the upcoming `debug/` extraction as well.
+- **Why:** Factorio crashes on the first invocation of a function that contains an inline `require()` with "Require can't be used outside of control.lua parsing."
 
```

### F3

```diff
--- a/squirrel_madness/scripts/debug/todo.md
+++ b/squirrel_madness/scripts/debug/todo.md
@@ -12,3 +12,3 @@
 ### 2. Extract `with_surface` helper to remove boilerplate
-- **Where:** `scripts/debug/module.lua:22-27`, `31-36`, `54-59`, `71-76`, `207-211`, `216-220`, `233-237`, `244-248`, `253-257`, `274-279`, `352-357` (and several more — ~15 sites total)
+- **Where:** every `game.surfaces[surface_index]` guard in `scripts/debug/module.lua` that returns `nil`; a few guards return `0` and must keep that
 - **Action:** Define `local function with_surface(surface_index, fn) storage_lib.ensure(); local surface = game.surfaces[surface_index]; if not surface then return nil end; return fn(surface) end` at the top of `module.lua` and replace every repeated guard with a call to it.
@@ -22,5 +22,5 @@
 ### 4. Split into domain sub-modules
-- **Where:** `scripts/debug/module.lua` (504 lines)
+- **Where:** `scripts/debug/module.lua`
 - **Action:** Extract four sub-modules — `debug/regions.lua` (region/survey methods: `get_region_at_position`, `debug_resolve_survey`, `debug_get_survey_*`, `debug_show_survey_*`, `force_recompute_at_position`, `get_region_by_coord`, `debug_enqueue_active_regions`, `debug_process_region_refresh_queue`), `debug/squirrels.lua` (squirrel-state methods: `debug_spawn_squirrel`, `debug_kill_squirrel`, `debug_clear_surface_squirrels`, `debug_get_squirrel_*`, `debug_force_*`, `debug_squirrel_*`, `debug_advance_squirrel_runtime`, `debug_cleanup_empty_stashes`, `debug_refresh_*`), `debug/feeders.lua` (`debug_sync_feeders`, `debug_get_feeder_*`, `debug_show_feeder_*`, `debug_clear_feeder_*`, `seed_nut_trees_in_area`, `ensure_starting_grove`, `force_mature_all_saplings`, `force_recover_all_harvested_nut_trees`), `debug/retaliation.lua` (`debug_handle_player_step`, `debug_get_squirrel_incidents`, `debug_get_retaliation_*`, `debug_process_retaliation_*`). Keep `module.lua` as a thin aggregator that merges the four tables and calls `remote.add_interface`.
-- **Why:** At 504 lines this is the largest extracted sub-module; the four concerns (region/survey, squirrel state, feeders/habitat, retaliation/feedback) have no intra-group coupling and mirror the domain split already used in `selection/`.
+- **Why:** This is the largest extracted sub-module; the four concerns (region/survey, squirrel state, feeders/habitat, retaliation/feedback) have no intra-group coupling and mirror the domain split already used in `selection/`.
 
@@ -29,3 +29,3 @@
 ### 5. Fix `debug_get_squirrel_incidents` raw storage access
-- **Where:** `scripts/debug/module.lua:413` — reads `storage.squirrel_incidents` directly
+- **Where:** `scripts/debug/module.lua`, `debug_get_squirrel_incidents` — reads `storage.squirrel_incidents` directly
 - **Action:** Replace with a call to a public `incidents.list(surface_index)` function once the incidents module owns its storage fully.
@@ -36,3 +36,3 @@
 ### 6. `module.install` returns nothing
-- **Where:** `scripts/debug/module.lua:16`
+- **Where:** `scripts/debug/module.lua`, `module.install`
 - **Action:** Return the count of methods registered (e.g. `return table_size(interface_table)`) so tests can assert the interface was populated.
@@ -41,3 +41,3 @@
 ### 7. No key grouping in the remote interface table
-- **Where:** `scripts/debug/module.lua:21-501`
+- **Where:** `scripts/debug/module.lua`, the interface table
 - **Action:** After the split in item 4, each domain file returns its own method table; grouping becomes structural automatically. No manual reordering needed now.
--- a/squirrel_madness/scripts/incidents/todo.md
+++ b/squirrel_madness/scripts/incidents/todo.md
@@ -2,3 +2,3 @@
 
-> Captured after mechanical extraction (181 lines). None of these are required for the move to be correct; each is a follow-up improvement.
+> Captured after mechanical extraction. None of these are required for the move to be correct; each is a follow-up improvement.
 
@@ -12,4 +12,4 @@
 ### 4. Move `force_has_technology` gate out of `module.relocate_selected_squirrel`
-- **Where:** `scripts/incidents/module.lua:185-188`
-- **Action:** Move the technology check into the runtime `on_custom_input` dispatcher (`scripts/runtime.lua:289-290`) so `module.relocate_selected_squirrel` is a pure mechanic that callers can invoke without repeating the guard. Low priority.
+- **Where:** `scripts/incidents/module.lua`, `module.relocate_selected_squirrel`
+- **Action:** Move the technology check into the runtime `on_custom_input` dispatcher in `scripts/runtime.lua` so `module.relocate_selected_squirrel` is a pure mechanic that callers can invoke without repeating the guard. Low priority.
 - **Why:** The procedural gate mixed into a mechanic function makes the function harder to test in isolation and harder to call from future input paths.
@@ -17,3 +17,3 @@
 ### 5. No internal split needed
-- **Where:** `scripts/incidents/module.lua` (181 lines total)
+- **Where:** `scripts/incidents/module.lua`
 - **Decision:** Below the split threshold. Do not introduce sub-files unless the module grows substantially (e.g. dedicated query/reporting functions added later).
--- a/squirrel_madness/scripts/retaliation/todo.md
+++ b/squirrel_madness/scripts/retaliation/todo.md
@@ -14,4 +14,4 @@
 ### 2. Split module into `waves.lua` and `feedback.lua`
-- **Where:** `scripts/retaliation/module.lua` (~510 lines total)
-- **Action:** Move wave-scheduling logic (`retaliation_wave_unit_name`, `retaliation_wave_member_count`, `resolve_retaliation_spawner`, `create_retaliation_command`, `launch_retaliation_wave`, `module.process_waves`, ~lines 160-319) into `scripts/retaliation/waves.lua`. Move player-notification and feedback-expiry logic (`module.notify`, `module.notify_relocation`, `module.process_feedback_expiry`, ~lines 321-496) into `scripts/retaliation/feedback.lua`. Keep `module.lua` as a thin aggregator like `scripts/selection/module.lua`.
+- **Where:** `scripts/retaliation/module.lua`
+- **Action:** Move wave-scheduling logic (`retaliation_wave_unit_name`, `retaliation_wave_member_count`, `resolve_retaliation_spawner`, `create_retaliation_command`, `launch_retaliation_wave`, `module.process_waves`) into `scripts/retaliation/waves.lua`. Move player-notification and feedback-expiry logic (`module.notify`, `module.notify_relocation`, `module.process_feedback_expiry`) into `scripts/retaliation/feedback.lua`. Keep `module.lua` as a thin aggregator like `scripts/selection/module.lua`.
 - **Why:** The file is at the same size threshold where `selection/` was split; the two concerns (wave launching vs. player notifications) have no coupling to each other.
@@ -19,3 +19,3 @@
 ### 4. Annotate `connected_force_players` as intentionally private
-- **Where:** `scripts/retaliation/module.lua:92-102`
+- **Where:** `scripts/retaliation/module.lua`, `connected_force_players`
 - **Action:** Add a comment: `-- private: only retaliation uses this; promote to a shared util if a second consumer appears`.
@@ -26,3 +26,3 @@
 ### 5. Remove `module.storage_feedback()` once the debug remote has a reporting function
-- **Where:** `scripts/retaliation/module.lua:568-570`, called by `debug_get_retaliation_feedback` in `scripts/debug/module.lua:401-418`
+- **Where:** `scripts/retaliation/module.lua`, called by `debug_get_retaliation_feedback` in `scripts/debug/module.lua`
 - **Action:** `module.storage()` is already removed. `module.storage_feedback()` stays because the debug remote reads the raw feedback entries. Give the debug remote a reporting function instead, then delete the accessor.
```

### F4

```diff
--- a/squirrel_madness/scripts/debug/todo.md
+++ b/squirrel_madness/scripts/debug/todo.md
@@ -8,3 +8,3 @@
 - **Where:** any future edit to `scripts/debug/module.lua` or planned sub-modules
-- **Action:** All cross-module requires MUST be top-level (file head), never inside function bodies. If a cycle would form, restructure ownership rather than using a lazy require.
+- **Action:** Put cross-module requires at the top of the file, not inside function bodies. If a cycle would form, restructure ownership rather than using a lazy require.
 - **Why:** Factorio crashes on first invocation of any function containing an inline `require()`. Already followed in this module — listed here as a permanent constraint for future edits.
--- a/squirrel_madness/scripts/incidents/todo.md
+++ b/squirrel_madness/scripts/incidents/todo.md
@@ -8,3 +8,3 @@
 - **Where:** any future edit to `scripts/incidents/module.lua` or related sub-modules
-- **Action:** All cross-module requires MUST be top-level (file head), never inside function bodies. If a cycle would form, restructure ownership (move the called function into the caller's module) rather than using a lazy require.
+- **Action:** Put cross-module requires at the top of the file, not inside function bodies. If a cycle would form, restructure ownership (move the called function into the caller's module) rather than using a lazy require.
 - **Why:** Factorio crashes on the first invocation of a function that contains an inline `require()` with "Require can't be used outside of control.lua parsing."
--- a/squirrel_madness/scripts/retaliation/todo.md
+++ b/squirrel_madness/scripts/retaliation/todo.md
@@ -8,3 +8,3 @@
 - **Where:** any future edit to `scripts/retaliation/module.lua` or its planned sub-modules (`waves.lua`, `feedback.lua`)
-- **Action:** All cross-module requires MUST be top-level (file head), never inside function bodies. If a cycle would form, restructure ownership (move the called function into the caller's module) rather than using a lazy require.
+- **Action:** Put cross-module requires at the top of the file, not inside function bodies. If a cycle would form, restructure ownership (move the called function into the caller's module) rather than using a lazy require.
 - **Why:** Factorio crashes on the first invocation of a function that contains an inline `require()` with "Require can't be used outside of control.lua parsing."
```

### F5

```diff
--- a/docs/lua-guidelines.md
+++ b/docs/lua-guidelines.md
@@ -2,3 +2,3 @@
 
-These rules capture hard-won lessons from working with the Factorio 2.1 Lua API. Follow them exactly; violating them causes silent data loss or crashes that are difficult to debug.
+Rules for Factorio 2.1 Lua in this mod. Many of these mistakes raise no error when the mod loads: they lose data silently, or crash only when the code runs.
 
```

### F6

```diff
--- a/.claude/skills/skill-creator/SKILL.md
+++ b/.claude/skills/skill-creator/SKILL.md
@@ -305,4 +305,2 @@ This is the heart of the loop. You've run the test cases, the user has reviewed
 
-This task is pretty important (we are trying to create billions a year in economic value here!) and your thinking time is not the blocker; take your time and really mull things over. I'd suggest writing a draft revision and then looking at it anew and making improvements. Really do your best to get into the head of the user and understand what they want and need.
-
 ### The iteration loop
```

### F7

```diff
--- a/.claude/skills/skill-creator/SKILL.md
+++ b/.claude/skills/skill-creator/SKILL.md
@@ -448,3 +448,3 @@ If you're in Cowork, the main things to know are:
 - You don't have a browser or display, so when generating the eval viewer, use `--static <output_path>` to write a standalone HTML file instead of starting a server. Then proffer a link that the user can click to open the HTML in their browser.
-- For whatever reason, the Cowork setup seems to disincline Claude from generating the eval viewer after running the tests, so just to reiterate: whether you're in Cowork or in Claude Code, after running tests, you should always generate the eval viewer for the human to look at examples before revising the skill yourself and trying to make corrections, using `generate_review.py` (not writing your own boutique html code). Sorry in advance but I'm gonna go all caps here: GENERATE THE EVAL VIEWER *BEFORE* evaluating inputs yourself. You want to get them in front of the human ASAP!
+- Launch the eval viewer (Step 4) with `generate_review.py` before you revise the skill, so that the user sees the examples first. This applies in Cowork and in Claude Code.
 - Feedback works differently: since there's no running server, the viewer's "Submit All Reviews" button will download `feedback.json` as a file. You can then read it from there (you may have to request access first).
```

### F8

```diff
--- a/.claude/skills/skill-creator/scripts/improve_description.py
+++ b/.claude/skills/skill-creator/scripts/improve_description.py
@@ -131,3 +131,3 @@ Based on the failures, write a new and improved description that is more likely
 
-Concretely, your description should not be more than about 100-200 words, even if that comes at the cost of accuracy. There is a hard limit of 1024 characters — descriptions over that will be truncated, so stay comfortably under it.
+The hard limit is 1024 characters, and a longer description is truncated, so stay comfortably under it.
 
```

### F9

```diff
--- a/.claude/skills/skill-creator/references/schemas.md
+++ b/.claude/skills/skill-creator/references/schemas.md
@@ -227,3 +227,3 @@ Output from Benchmark mode. Located at `benchmarks/<timestamp>/benchmark.json`.
     "skill_path": "/path/to/pdf",
-    "executor_model": "claude-sonnet-4-20250514",
+    "executor_model": "<model-id-of-the-executor>",
     "analyzer_model": "most-capable-model",
```

### F10

```diff
--- a/.claude/skills/skill-creator/agents/grader.md
+++ b/.claude/skills/skill-creator/agents/grader.md
@@ -219,3 +219,3 @@ Write a JSON file with this structure:
 - **Be specific**: Quote the exact text that supports your verdict
-- **Be thorough**: Check both transcript and output files
+- **Check both sources**: Read the transcript and the output files
 - **Be consistent**: Apply the same standard to each expectation
```

### F11

```diff
--- a/.claude/skills/find-docs/SKILL.md
+++ b/.claude/skills/find-docs/SKILL.md
@@ -48,3 +48,3 @@ npx ctx7@latest docs <libraryId> "<query>"
 
-You MUST call `library` first to obtain a valid library ID UNLESS the user explicitly provides a library ID in the format `/org/project` or `/org/project/version`.
+Call `library` first to obtain a valid library ID, unless the user or a project document gives you one in the format `/org/project` or `/org/project/version`.
 
```

### F12

```diff
--- a/.claude/skills/skill-creator/agents/comparator.md
+++ b/.claude/skills/skill-creator/agents/comparator.md
@@ -64,4 +64,4 @@ For each output (A and B):
 1. **Score each criterion** on the rubric (1-5 scale)
-2. **Calculate dimension totals**: Content score, Structure score
-3. **Calculate overall score**: Average of dimension scores, scaled to 1-10
+2. **Calculate dimension totals** with a short script, not by hand: Content score, Structure score
+3. **Calculate overall score** in the same script: Average of dimension scores, scaled to 1-10
 
```
