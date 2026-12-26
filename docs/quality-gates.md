# Quality Gates — squirrel_madness

Two gates go beyond `npm test`: the **CRAP check** finds complex functions with too few tests and blocks a merge. **Mutation tests** find tests that do not notice wrong code, and block nothing.

## Setup

| | Windows without WSL | WSL | Linux |
|---|---|---|---|
| `npm test`, `npm run check:crap` | yes | yes | yes |
| `npm run lint:lua`, `npm run check:types` | runs on the pull request | yes | yes |
| `npm run test:mutation` | runs on GitHub, see [Mutation tests](#mutation-tests) | needs a Linux Factorio, see below | yes |

1. Install Node.js 22 and run `npm ci` in the root of the repository. In WSL, `npm run lint:lua` also needs glibc 2.38 or newer, for example from Ubuntu 24.04. Ubuntu 22.04 is too old.
2. Create `.env.local` in the root of the repository with the path to Factorio 2.1. Use only the line for your system:

   ```bash
   # Windows without WSL, with forward slashes
   FACTORIO_PATH="C:/Program Files/Factorio/bin/x64/factorio.exe"
   # WSL
   FACTORIO_PATH="/mnt/c/Program Files/Factorio/bin/x64/factorio.exe"
   # Linux, where the headless server is enough
   FACTORIO_PATH="/home/me/factorio/bin/x64/factorio"
   ```

   If you use one checkout on Windows and in WSL, leave `FACTORIO_PATH` out of this file, because both systems read it but write paths differently. Set it as an environment variable in each system instead. Do not run the tests on both systems at the same time: they share `../.factorio-test/`.

3. If `../.factorio-test/mods/` contains no `factorio-test_*.zip`, create the folder and copy the zip from `tools/factorio-test/` into it. The automatic download needs a Factorio login.
4. Run `npm run check:crap`. The setup is done when the output contains `Tests: <n> passed (<n> total)` with two equal numbers, and `CRAP check: <n> functions, 0 new or worse`.

### Linux Factorio for mutation tests in WSL

1. Download the headless Linux server from <https://factorio.com/download>, in the version that [checks.yml](../.github/workflows/checks.yml) uses.
2. Unpack it in the Linux file system, because `/mnt/c` is slow:

   ```bash
   mkdir ~/factorio-headless
   tar -xJf factorio-headless_linux_<version>.tar.xz -C ~/factorio-headless
   ```

3. Add a second path to `.env.local`, and leave `FACTORIO_PATH` on the Windows game:

   ```bash
   FACTORIO_LINUX_PATH="/home/me/factorio-headless/factorio/bin/x64/factorio"
   ```

4. Run `npm run test:mutation -- squirrel_madness/scripts/util/position.lua`. The setup is done when the output ends with `Mutation score:`.

## Dashboard

<https://yulivee.github.io/SquirrelTrouble/> shows how the test count, the line coverage, and the CRAP scores develop. Every merge into `main` that passes all checks adds one point, so after a failed run the page shows the last good merge.

- [collect-metrics.js](../scripts/collect-metrics.js) reads the numbers from the last test run. It also runs on pull requests, where the `metrics` artifact of the run holds the result.
- [publish-metrics.sh](../scripts/publish-metrics.sh) adds them to `history.jsonl` on the `metrics` branch. This branch holds the only copy of the history, so do not delete it.
- [tools/dashboard/index.html](../tools/dashboard/index.html) is the page. To preview it, put a `history.jsonl` next to it and serve the folder, for example with `npx http-server tools/dashboard`. Do not commit that file.

The coverage counts only lines inside functions. A function that no test calls counts with all its lines as not covered.

## CRAP check

The score of a function rises with its complexity and falls with its line coverage. The formula and the limit are at the top of [check-crap.js](../scripts/check-crap.js). Full coverage brings the score down to the complexity, so split a function whose complexity alone is above the limit. For every other function that fails, add tests.

`tools/crap-baseline.json` holds the older functions above the limit, each with the score it may have at most. Its key is the file path and the function name. Change it in two cases only:

- **You moved or renamed a listed function:** edit its key by hand and keep the score. Otherwise the check treats it as new.
- **You improved a listed function:** after `npm run check:crap`, run `node scripts/check-crap.js ../.factorio-test/script-output/lcov.info --update-baseline`. It only lowers scores and removes entries. When any function is new or worse, it fails and changes nothing, so fix that function first.

## Mutation tests

The script changes one Lua file in many small ways. For each change it runs the tests of that file, and then all tests if those pass. A change that no test notices is a **survivor**. A file without its own test file takes much longer, because each change needs a run of all tests.

- **Local:** `npm run test:mutation -- <lua file>` writes `mutation-report.html`.
- **GitHub:** push your branch, then run `gh workflow run mutation.yml --ref <branch> -f file=<lua file>`. Without `--ref` it tests `main`. The report is an artifact of the run.
- **Every night, not active yet:** with its schedule turned on, the same workflow tests each script on `main` that changed, or whose test file changed, since the last successful night. The schedule stays off until the large modules are split.

Go through every survivor. If the change makes the mod behave differently, add a test that fails with it. If the behavior stays the same, no test can notice it, so leave it: a score below 100 % is normal.
