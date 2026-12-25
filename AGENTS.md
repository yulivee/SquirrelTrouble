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
- Commit only paths that exist on every contributor's machine. Before changing the debug setup, read [.vscode/settings.json.example](.vscode/settings.json.example): `.vscode/settings.json` is gitignored and personal; shared changes go into the example file.
- If an assistant response would exceed roughly 30 lines, write it to a markdown file in `planning/notes/` and point the user to that file instead of sending it as chat prose.

## Milestones

- If the user asks to implement a milestone, first read its issue under the epic [#44](https://github.com/yulivee/SquirrelTrouble/issues/44). If the issue has a blocker that is still open, or unchecked items under `Open questions`, stop, surface them to the user, and resolve them before implementing the affected part of the milestone.
- When planning milestones, explicitly note whether a playtest is a hard stop before further milestone work and summarize what that playtest must validate.
- Manual playtests are the last resort: cover a milestone with runtime tests, and write a playtest only for what a human must judge, such as looks, feel, and clarity. Before writing or changing a playtest, read and follow [docs/manual-playtests.md](docs/manual-playtests.md).

## Testing

- Every new behavior gets a runtime test that goes red without the change. Report missing tests you notice; add them when the task touches that feature.
- Verify behavior through runtime tests. Static tests are only for external artifacts, such as asset/file existence or similar non-behavioral build outputs.
- Run the smallest command that covers the change:
  - mod change: `npm test` (Node static tests, then Factorio integration tests through [scripts/test-factorio.sh](scripts/test-factorio.sh))
  - change to only sprite files, locale files, or `tools/tests/`: `npm run test:node`
  - one group of tests while you work: `bash scripts/test-factorio.sh run "incidents"`, where the text matches the test names (a Lua pattern; write `.` for a space)
  - watch mode: `npm run test:watch`
  - with a game window: `npm run test:gui`
- After a change to Lua code, also run `npm run lint:lua` (2 s) and `npm run check:types` (about 30 s), and fix every finding. They need no game ([scripts/check-lua.sh](scripts/check-lua.sh)).
- After a change to Lua code in `scripts/`, also run `npm run check:crap` (about 1 minute). It runs all runtime tests with line coverage and fails when a function is complex and badly tested (CRAP score above 30, [scripts/check-crap.js](scripts/check-crap.js)). Add tests or make the function simpler. Older functions above the limit are in `tools/crap-baseline.json` and must not get worse. After you improve one, run `node scripts/check-crap.js ../.factorio-test/script-output/lcov.info --update-baseline`. Do not use this to accept a worse score.
- To find weak tests, use mutation testing ([scripts/test-mutation.sh](scripts/test-mutation.sh)): `npm run test:mutation -- squirrel_madness/scripts/regions/math.lua regions.math` changes the file in many small ways and lists the changes that no test notices in `mutation-report.html`. Some of them do not change the behavior, so do not aim for 100 %. It needs a Linux Factorio in `FACTORIO_PATH`; without one, start the `Mutation tests` workflow on GitHub.
- GitHub Actions runs the Node tests, both Lua checks, all runtime tests, and the CRAP check on every pull request ([.github/workflows/checks.yml](.github/workflows/checks.yml)). A failure blocks the merge into `main`. Keep the zip in `tools/factorio-test/`: it is the FactorioTest mod that this job installs, not a release of our mod, and [its README](tools/factorio-test/README.md) says why it is committed.
- Start Factorio only through these commands, also for a quick experiment: write a temporary test, run it, and delete it. Pass extra game options with `--factorio-args`.
- Check the total passed count, not merely the absence of `FAIL`: a load-time mis-wire makes a test file fail to load, which lowers the test count rather than reporting a failure.
- Test files live in `squirrel_madness/tests/`. Tests for `scripts/<pkg>/<sub>.lua` go in `tests/<pkg>/<sub>_test.lua`, one focused file per submodule. Cross-cutting tests (smoke, milestone) sit flat in `tests/`. Register each file with a `require` line in `scripts/tests.lua`.
- On WSL with a Windows `factorio.exe` (`FACTORIO_PATH` points to an `.exe`), Factorio logs and errors show Windows paths (`C:\…`). Convert them with `wslpath -u` before reading the files.

## Rule Files and References

- Before your first file change in a session, and before any git work, read and follow [docs/git.md](docs/git.md). It requires you to commit finished work without being asked.
- Before designing or changing gameplay, read the relevant sections of [docs/Roadmap.md](docs/Roadmap.md) and [docs/QUESTIONS.md](docs/QUESTIONS.md).
- Before naming a domain concept in code, tests, issues, or docs, use the term defined in [GLOSSARY.md](GLOSSARY.md).
- When working in `squirrel_madness/**/*.lua`, including splitting or growing a module package, read and follow [docs/lua-guidelines.md](docs/lua-guidelines.md).
- Before adding or changing a prototype, recipe, crafting machine, or technology, read and follow [docs/prototype-guidelines.md](docs/prototype-guidelines.md).
- Before adding or changing a window, a shortcut name in a message, a circuit connection, or a unit command, read and follow [docs/runtime-api-pitfalls.md](docs/runtime-api-pitfalls.md).
- To build a release, follow [docs/release-checklist.md](docs/release-checklist.md).
- Before making sprites or other graphics, read [docs/factorio-art-style-reference.md](docs/factorio-art-style-reference.md) for the style, and [docs/asset-requirements.md](docs/asset-requirements.md) for sizes, folders, and licenses.
- To inspect or change the state of a running game, for example in a playtest, use the debug commands in [docs/debug-helpers.md](docs/debug-helpers.md).

## Agent skills

### Issue tracker

GitHub Issues. See `docs/agents/issue-tracker.md`.

### Triage labels

Default labels. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
