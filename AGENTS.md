# squirrel_madness — Shared Agent Instructions

## Repo Purpose

This repository contains the `squirrel_madness` Factorio 2.1 mod plus supporting tooling for worldgen authoring, blueprint conversion, and automated testing.

The mod theme is scarcity, salvage, and ruined infrastructure. Prefer changes that reinforce circular-economy gameplay and ruined-world presentation over vanilla-style infinite extraction.

## Repo Layout

- `squirrel_madness/` is the mod root loaded by Factorio and the source of gameplay code.
- `manual testing/` (with a space) holds the milestone playtest checklists.
- `planning/` and brainstorming docs are design input, not the operational source of truth.

## Working Rules

- Prefer repo evidence over stale prose. When behavior docs and code disagree, update the docs or note the mismatch.
- Keep Space Age content behind `if mods["space-age"] then`.
- Register each Factorio runtime event exactly once in `control.lua` or its central derivative (`scripts/runtime.lua`). That handler is the dispatcher: filter by entity/input/context there, then call subsystem functions.
- In markdown and repo documentation, keep paths and links repo-relative unless an absolute path is genuinely necessary.
- Commit only paths that exist on every contributor's machine. Before changing the debug setup, read [.vscode/settings.json.example](.vscode/settings.json.example): `.vscode/settings.json` is gitignored and personal; shared changes go into the example file.
- If an assistant response would exceed roughly 30 lines, write it to a markdown file in `planning/` and point the user to that file instead of sending it as chat prose.

## Milestones

- If the user asks to implement a roadmap milestone, first check that milestone in [docs/planned.md](docs/planned.md) for any `Open questions to settle during implementation` note. If unresolved design questions are listed, do not guess silently. Stop, surface those questions to the user, and resolve them before implementing the affected part of the milestone.
- When planning milestones, explicitly note whether a playtest is a hard stop before further milestone work and summarize what that playtest must validate.
- For each milestone, create a manual playtest document for in-game testing. Before writing or changing a playtest, read [docs/manual-playtests.md](docs/manual-playtests.md).
- When updating manual playtests, reset any new or modified checklist items to `[ ]`. Revalidation must be explicit.

## Testing

- Every new behavior gets a runtime test that goes red without the change. When you see a feature with missing tests, add them.
- Verify behavior through runtime tests. Static tests are only for external artifacts, such as asset/file existence or similar non-behavioral build outputs.
- Run the smallest command that covers the change:
  - mod change: `npm test` (Node tool tests, then Factorio integration tests through [scripts/test-factorio.sh](scripts/test-factorio.sh))
  - change in `tools/` only: `npm run test:node`
  - watch mode: `npm run test:watch`
- Check the total passed count, not merely the absence of `FAIL`: a load-time mis-wire makes a test file fail to load, which lowers the test count rather than reporting a failure.
- Test files live in `squirrel_madness/tests/`. Tests for `scripts/<pkg>/<sub>.lua` go in `tests/<pkg>/<sub>_test.lua`, one focused file per submodule. Cross-cutting tests (smoke, milestone) sit flat in `tests/`. Register each file with a `require` line in `scripts/tests.lua`.
- On WSL with a Windows `factorio.exe` (`FACTORIO_PATH` points to an `.exe`), keep Windows path semantics in mind for test execution and failures.

## Rule Files and References

- Before doing git work, read and follow [docs/git.md](docs/git.md).
- When working in `squirrel_madness/**/*.lua`, including splitting or growing a module package, read and follow [docs/lua-guidelines.md](docs/lua-guidelines.md).
- Before adding or changing an event handler, read [docs/hooks.md](docs/hooks.md).
- Before making sprites or other graphics, read [docs/factorio-art-style-reference.md](docs/factorio-art-style-reference.md).
- Before using a Factorio API you are not sure about, look it up in this order; the library ID and paths are in [docs/lua-guidelines.md](docs/lua-guidelines.md):
  1. Context7, to find the API and what it does. Its snippets are partly rewritten summaries, so exact types and signatures can be wrong.
  2. The local HTML docs in the Factorio install, for exact types and signatures. They always match the installed version.
  3. The local `data/changelog.txt`, to find what changed between Factorio versions.

## Stable Factorio Rules

- Use `data:extend(...)` only in data stage files.
- Use `storage.*` for persistent runtime state.
- Internal helper entities should stay hidden from normal player interaction unless a task explicitly calls for debug visibility.
- Keep generated assets and generated Lua outputs reproducible from source tooling rather than hand-maintained.

## Agent skills

### Issue tracker

Issues live in GitHub Issues on `yulivee/SquirrelTrouble`, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default triage labels are used as-is (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
