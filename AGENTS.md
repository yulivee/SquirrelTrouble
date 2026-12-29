# squirrel_madness — Shared Agent Instructions

## Repo Purpose

`squirrel_madness` is a Factorio 2.1 mod about squirrels in the forests around a growing factory, and how the engineer's industry changes their behaviour. Prefer changes that keep the ecology legible to the player and preserve vanilla progression.

## Repo Layout

- `squirrel_madness/` is the mod root loaded by Factorio and the source of gameplay code.
- `manual testing/` (with a space) holds the milestone playtest checklists.
- [docs/Roadmap.md](docs/Roadmap.md) is the vision for the mod: its rules and where it is heading, including parts that are not built yet. The epic [#44](https://github.com/yulivee/SquirrelTrouble/issues/44) holds the open milestones, one sub-issue each, and their order.
- `planning/notes/` holds dated notes and long agent replies. They are snapshots; the code and `docs/` win over them.

## Working Rules

- Prefer repo evidence over stale prose. When behavior docs and code disagree, update the docs or note the mismatch.
- Internal helper entities should stay hidden from normal player interaction unless a task explicitly calls for debug visibility.
- In markdown and repo documentation, keep paths and links repo-relative unless an absolute path is genuinely necessary.
- Commit only paths that exist on every contributor's machine. Before changing the debug setup, read [how the debugger finds its profile](README.md#get-the-factorio-debugger-running) and [.vscode/settings.json.example](.vscode/settings.json.example): `.vscode/settings.json` is gitignored and personal; shared changes go into the example file.
- Contributors work on Windows, WSL, and Linux, so every setup step, script, and example must work on all three. Where they differ, give the command for each system. Before you shorten setup docs, check that each system still has all its steps. In the pull request, name the systems you did not test.
- If an assistant response would exceed roughly 30 lines, write it to a markdown file in `planning/notes/` and point the user to that file instead of sending it as chat prose.

## Milestones

- If the user asks to implement a milestone, first read its issue under the epic [#44](https://github.com/yulivee/SquirrelTrouble/issues/44). If the issue has a blocker that is still open, or unchecked items under `Open questions`, stop, surface them to the user, and resolve them before implementing the affected part of the milestone.
- When planning milestones, explicitly note whether a playtest is a hard stop before further milestone work and summarize what that playtest must validate.
- Manual playtests are the last resort: cover a milestone with runtime tests, and write a playtest only for what a human must judge, such as looks, feel, and clarity. Before writing or changing a playtest, read and follow [docs/manual-playtests.md](docs/manual-playtests.md).

## Testing

- Write and test the mod and its behavior in Lua. Write and test tools and checks of files in Node.
- Every new behavior of the mod gets a runtime test that goes red without the change. Report missing tests you notice; add them when the task touches that feature.
- Verify the behavior of the mod through runtime tests. Static tests are only for external artifacts, such as asset/file existence or similar non-behavioral build outputs.
- Run the smallest command that covers the change:
  - mod change: `npm test` (Node static tests, then Factorio integration tests through [scripts/test-factorio.js](scripts/test-factorio.js))
  - change to only sprite files, locale files, Node scripts in the root folder `scripts/`, or `tools/tests/`: `npm run test:node`
  - one group of tests while you work: `node scripts/test-factorio.js run "incidents"`, where the text matches the test names (a Lua pattern; write `.` for a space)
  - watch mode: `npm run test:watch`
  - with a game window: `npm run test:gui`
- After a change to Lua code, also run `npm run lint:lua` (2 s) and `npm run check:types` (about 10 s), and fix every finding. They need no game ([scripts/check-lua.sh](scripts/check-lua.sh)). On Windows without WSL, run `npm run lint:rules`, the part of `lint:lua` that needs only Node.
- After a change to Lua code in `scripts/`, also run `npm run check:crap` (about 1 minute). It fails when a function is complex and badly tested. When it fails, before you change `tools/crap-baseline.json`, to set up a new machine (Windows, WSL, or Linux), and to find weak tests with mutation tests, read and follow [docs/quality-gates.md](docs/quality-gates.md).
- After a change to Lua code in `scripts/`, or to the tests of a script, finish with `npm run check:mutation`, once the implementation is complete and all other checks pass. It measures whether the tests notice wrong code in the lines that you changed, and in the whole script. This takes a few minutes for each script, so run it in the background. While your changed lines or the whole script score below 80 %, add tests for the survivors that it prints, and run it again. Never change the target, and never change code only to raise the score. When the remaining survivors are harmless, follow the [mutation check](docs/quality-gates.md#mutation-check), and tell the user the reason that you wrote. Leave the label `harmless-approved` to the user: it says that a person checked your reasons.
- After a change to a Node script in the root folder `scripts/`, or to its test in `tools/tests/`, run `npm run check:crap:node` (a few seconds, on every system, without Factorio). It is the part of `npm run check:crap` for the Node scripts. There is no baseline for them, so when it fails, add tests or split the function.
- To find missing tests of a Node script, run `npm run test:mutation -- scripts/<name>.js` (about 1 minute, on every system, without Factorio). [Mutation tests of the Node scripts](docs/quality-gates.md#mutation-tests-of-the-node-scripts) explains the results.
- After a change to a Node script in the root folder `scripts/`, or to a file in `tools/tests/`, finish with `npm run check:mutation` too, with the same rules as for Lua code. It measures all Node scripts in one run, which takes a few minutes, on every system and without Factorio.
- Open a pull request only when every check above that your change needs is green for the code that you push: the check has ended, and you have read its result. While one still runs in the background, wait for it. Do the same before you push more code to an open pull request. Only when a check cannot run on this machine, open the pull request as a draft, say so there, and wait for the result on GitHub.
- GitHub Actions runs the Node tests, both Lua checks, all runtime tests, the CRAP check of both languages, and the mutation check of the changed scripts on every pull request ([.github/workflows/checks.yml](.github/workflows/checks.yml)). A failure blocks the merge into `main`. When only documentation changed, it runs just the Node tests, the CRAP check of the Node scripts, and luacheck ([needs-tests.js](scripts/needs-tests.js) decides that). Keep the zip in `tools/factorio-test/`: it is the FactorioTest mod that this job installs, not a release of our mod, and [its README](tools/factorio-test/README.md) says why it is committed.
- Start Factorio only through these commands, also for a quick experiment: write a temporary test, run it, and delete it. Pass extra game options with `--factorio-args`.
- Test files live in `squirrel_madness/tests/`. Tests for `scripts/<pkg>/<sub>.lua` go in `tests/<pkg>/<sub>_test.lua`, one focused file per submodule. All other tests go in the file named after the behavior they test, for example `tests/research_progression_test.lua`; the behavior decides, not the module that runs last. Tests that only check definitions, such as the values of a prototype or recipe, go in `tests/prototypes/`. Never name a test file or a `describe` after a milestone. Register each file with a `require` line in `scripts/tests.lua`; `npm run test:node` fails for a file without one.
- On WSL with a Windows `factorio.exe` (`FACTORIO_PATH` points to an `.exe`), Factorio logs and errors show Windows paths (`C:\…`). Convert them with `wslpath -u` before reading the files.

## Rule Files and References

- Before your first file change in a session, and before any git work, read and follow [docs/git.md](docs/git.md). It requires you to commit finished work without being asked.
- Before designing or changing gameplay, read the relevant sections of [docs/Roadmap.md](docs/Roadmap.md) and [docs/QUESTIONS.md](docs/QUESTIONS.md).
- Before naming a domain concept in code, tests, issues, or docs, use the term defined in [GLOSSARY.md](GLOSSARY.md).
- When working in `squirrel_madness/**/*.lua`, including splitting or growing a module package, read and follow [docs/lua-guidelines.md](docs/lua-guidelines.md).
- Before adding an entity that players can place, writing code that replaces, moves, or removes an entity, or storing data about an entity, read and follow your cases in [docs/entity-checklist.md](docs/entity-checklist.md).
- Before changing the shape of data in `storage`, a file in `migrations/`, or `on_configuration_changed`, read and follow [docs/old-saves.md](docs/old-saves.md).
- Before adding or changing a prototype, recipe, crafting machine, or technology, read and follow [docs/prototype-guidelines.md](docs/prototype-guidelines.md).
- Before adding or changing a window, a shortcut name in a message, a circuit connection, or a unit command, and before reading `player.opened`, read and follow [docs/runtime-api-pitfalls.md](docs/runtime-api-pitfalls.md).
- To build a release, follow [docs/release-checklist.md](docs/release-checklist.md).
- Before making sprites or other graphics, read [docs/factorio-art-style-reference.md](docs/factorio-art-style-reference.md) for the style, and [docs/asset-requirements.md](docs/asset-requirements.md) for sizes, folders, and licenses.
- To inspect or change the state of a running game, for example in a playtest, use the debug commands in [docs/debug-helpers.md](docs/debug-helpers.md).

## Agent skills

### Issue tracker

GitHub Issues. Before you create or change an issue, read and follow `docs/agents/issue-tracker.md`.

### Triage labels

Default labels. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
