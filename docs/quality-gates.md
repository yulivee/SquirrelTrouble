# Quality Gates — squirrel_madness

`npm run lint:lua` runs luacheck and `npm run lint:rules`, our own [rules for Lua code](../scripts/check-lua-rules.js) that no other tool knows. Each finding says what to do instead. To add a rule, give it a message there, and a bad and a good example in [its test](../tools/tests/check-lua-rules.test.js).

Two gates go beyond `npm test`: the **CRAP check** finds complex functions with too few tests and blocks a merge. **Mutation tests** find tests that do not notice wrong code. The [mutation check](#mutation-check) runs them for the scripts that you changed, on your computer and on every pull request, and blocks a merge too.

## Setup

| | Windows without WSL | WSL | Linux |
|---|---|---|---|
| `npm test`, `npm run check:crap`, `npm run check:crap:node`, `npm run lint:rules` | yes | yes | yes |
| `npm run lint:lua`, `npm run check:types` | runs on the pull request | yes | yes |
| `npm run test:mutation` and `npm run check:mutation` for [Node scripts](#mutation-tests-of-the-node-scripts) | yes | yes | yes |
| `npm run test:mutation` and `npm run check:mutation` for Lua scripts | runs on GitHub, see [Mutation tests](#mutation-tests) | needs a Linux Factorio, see below | yes |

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
4. Run `npm run check:crap`. The setup is done when the output contains `Tests: <n> passed (<n> total)` with two equal numbers, and `CRAP check: <n> functions, 0 new or worse above 15` twice: first for the Node scripts, then for the mod.

### Linux Factorio for mutation tests in WSL

1. Download the headless Linux server from <https://factorio.com/download>, in the version that [factorio-version.sh](../tools/factorio-version.sh) names.
2. Unpack it in the Linux file system, because `/mnt/c` is slow:

   ```bash
   mkdir ~/factorio-headless
   tar -xJf factorio-headless_linux_<version>.tar.xz -C ~/factorio-headless
   ```

3. Add a second path to `.env.local`, and leave `FACTORIO_PATH` on the Windows game:

   ```bash
   FACTORIO_LINUX_PATH="/home/me/factorio-headless/factorio/bin/x64/factorio"
   ```

4. Run `npm run test:mutation -- squirrel_madness/scripts/util/position.lua`. The setup is done when the output contains `Mutation score:`.

## Dashboard

<https://yulivee.github.io/SquirrelTrouble/metrics/> shows how the test count, the line and branch coverage, and the CRAP scores develop. Its heatmap leads from a module to its files and functions. It also shows which functions are both complex and badly tested. Every merge into `main` that passes all checks adds one point, so after a failed run the page shows the last good merge. A merge that changes only documentation adds no point, because it is not measured.

The mutation scores are those of the Lua scripts. They come from the [nightly run](#mutation-tests), so they can belong to an older commit than the other numbers. The page names that commit. Click a tile of the heatmap to see which changes no test notices in a file.

- [collect-metrics.js](../scripts/collect-metrics.js) reads the numbers from the last `npm run check:crap` and `npm run test:branches`. It also runs on pull requests, where the `metrics` artifact of the run holds the result.
- [publish-metrics.sh](../scripts/publish-metrics.sh) adds the totals to `history.jsonl` on the `metrics` branch and keeps the functions of the newest merge in `latest.json`. For the mutation scores it does the same with `mutation-history.jsonl` and `mutation-latest.json`. This branch holds the only copy of the history, so do not delete it.
- [collect-mutation-metrics.js](../scripts/collect-mutation-metrics.js) joins the results of all scripts. It fails when a script is missing, so the page never shows an incomplete night.
- [tools/dashboard/index.html](../tools/dashboard/index.html) is the page. To preview it, put the four files from the `metrics` branch next to it and serve the folder, for example with `npx http-server tools/dashboard`. Do not commit these files.
- The root of the site is free for a page that presents the mod. Each deployment replaces the whole site, so the `dashboard` jobs in [checks.yml](../.github/workflows/checks.yml) and [mutation.yml](../.github/workflows/mutation.yml) must both publish that page together with the dashboard.

Both kinds of coverage count only code inside functions. A function that no test calls counts as not covered.

- **Line coverage** is the share of lines that ran. The CRAP check uses it.
- **Branch coverage** is the share of outcomes that happened. Each condition of `if`, `elseif`, `while`, and `repeat`, and each left side of `and` and `or`, has two: true and false. `for` loops do not count. To measure this, `npm run test:branches` runs the tests on a copy of the mod in which [branch-coverage.js](../scripts/branch-coverage.js) wrapped every condition. No check fails because of it.

## CRAP check

The score of a function rises with its complexity and falls with its line coverage. The formula and the limit are at the top of [check-crap.js](../scripts/check-crap.js). Full coverage brings the score down to the complexity, so split a function whose complexity alone is above the limit. For every other function that fails, add tests.

`npm run check:crap` checks both languages, with the same formula, limit, and report. First it checks the [Node scripts](#crap-check-of-the-node-scripts), and it stops there when one of their functions fails. Then it runs the runtime tests and checks the Lua code of the mod. On GitHub, two jobs check the two languages, so a pull request always shows the results of both.

`tools/crap-baseline.json` holds the older Lua functions above the limit, each with the score it may have at most. Its key is the file path and the function name. Change it in two cases only:

- **You moved or renamed a listed function:** edit its key by hand and keep the score. Otherwise the check treats it as new.
- **You improved a listed function:** after `npm run check:crap`, run `node scripts/check-crap.js --update-baseline`. It only lowers scores and removes entries. When any function is new or worse, it fails and changes nothing, so fix that function first.

### CRAP check of the Node scripts

`npm run check:crap:node` checks only the Node scripts in `scripts/`. It takes a few seconds and needs no Factorio. On GitHub, the job `Node tests and luacheck` runs it on every pull request.

[check-crap-node.js](../scripts/check-crap-node.js) runs the tests in `tools/tests/` with the coverage of Node, and fails when one of them fails. These differences to the Lua code matter:

- There is no baseline: no function may be above the limit.
- A script that no test loads counts as not covered, and the report names it.
- A function that no test calls counts as not covered. When several functions start in the same line and Node does not name them clearly, they count as covered only when the tests call all of them.
- Node measures whole lines, so the coverage of a function in a single line does not show which of its branches ran. Only [mutation tests](#mutation-tests-of-the-node-scripts) show that.
- `if`, `? :`, each loop, `catch`, each `case` with a value, `&&`, `||`, `??`, their assignment forms, and `?.` count as one branch each.

## Mutation tests

The script changes one Lua file in many small ways. For each change it runs the tests of that file, then all fast tests, and then the slow tests in several games at the same time. It stops at the first failure. A change that no test notices is a **survivor**. A file without its own test file takes much longer, because each change needs a run of all fast tests.

Slow tests are groups that simulate a long time in the game. They have a tag directly before their `describe`, for example `tags("slow_belts")`. All groups with the same tag run one after the other in one game. Every test without such a tag counts as fast, so give a new group that needs more than a second the tag `slow_other`. Before the first change, the script runs the full suite and all parts once. It stops when they do not contain the same tests.

- **Local:** `npm run test:mutation -- <lua file>` writes the results to `mutation-reports/`. Two runs at the same time do not disturb each other, unless they test the same file: then the last one to finish overwrites the results of the other.
- **GitHub:** push your branch, then run `gh workflow run mutation.yml --ref <branch> -f file=<lua file>`. Without `--ref` it tests `main`. The artifact of the run holds the results. With `file=all` it tests every Lua script, each in its own job, and all [Node scripts](#mutation-tests-of-the-node-scripts) in one job, see [Baseline of the mutation scores](#baseline-of-the-mutation-scores).
- **Every night:** the same workflow tests every script on `main` and publishes the scores of the Lua scripts on the [dashboard](#dashboard). It skips the night when `main` has no new commit. When the job of a Lua script fails, the dashboard keeps the last complete night: repeat the failed jobs with `gh run rerun <run id> --failed`. To update the dashboard at once, run `gh workflow run mutation.yml -f file=all`. The run leaves out `constants.lua`, because the tests calculate with the constants and pass with other values too.

Each run writes two files with the name of the script, for example `squirrels-flee`:

- **`.html`** is a web page that shows each change in the code.
- **`.json`** holds the same results as data, to compare two runs: the file, the commit (with `-dirty` when you had uncommitted changes), the score, the number of changes, how many of them the tests noticed, and each survivor. `timedOut` says how many of the noticed changes only made the tests run into the time limit. Test the script again when this number is high and the change cannot cause an endless loop. A survivor has its line and column, the code of that line, and the change from `original` to `replacement`. An empty `replacement` means that the code was removed. [mutation-results.js](../scripts/mutation-results.js) creates this file.

The score in the `.json` file and in the output leaves out changes of `nil` to `nil`, because no test can notice them. The web page still counts them, so its score can be lower.

Go through every survivor. If the change makes the mod behave differently, add a test that fails with it. If the behavior stays the same, no test can notice it, so leave it: a score below 100 % is normal.

The target is a score of at least **80 % for each script**. `constants.lua` does not count.

### Mutation tests of the Node scripts

The same command measures the tests of the Node scripts in `scripts/`. It needs no Factorio, and `npm ci` is the only setup step:

```bash
npm run test:mutation -- scripts/check-crap.js
npm run test:mutation -- scripts
```

The second line measures all Node scripts together, which takes a few minutes. The [mutation check](#mutation-check) uses the same scores.

The [nightly run](#mutation-tests) on GitHub measures all Node scripts in the job `Node scripts`, without Factorio. The summary of the run shows the score of each script, and the artifact `node-mutation` holds the results. The dashboard does not show them. To start this job only, run `gh workflow run mutation.yml -f file=node`, with `--ref <branch>` for a branch. When the job fails in a scheduled run, the run still counts as successful, so that the next night does not repeat all Lua scripts. So look at the jobs of the run, or start the job by hand.

[Stryker](https://stryker-mutator.io) makes the changes. For each change it runs only the test files in `tools/tests/` that reach the changed code. It uses 4 processes at the same time. To use fewer, set the variable `WORKERS`.

The results go to `mutation-reports-node/`, with one `.json` file for each script. They have the same format as [those of a Lua script](#mutation-tests), and the target is the same. The web page has the name of the script, or `index.html` after a run with all scripts. These differences matter when you read the results:

- A change that no test reaches is a survivor too. The web page shows it as "no coverage".
- Of a change over several lines, the `.json` file holds only the first and the last line.
- The condition `require.main === module` does not count. With a change there, each test that loads the script would start it, and with it Factorio or Stryker. So start a script only behind this condition, and keep the code there short: no test reaches it.
- A comment such as `// Stryker disable` in a script makes the run fail, because it would hide a survivor.
- `asset-paths.test.js` does not run, because it needs an installed Factorio. It tests no script.

### Mutation check

Run `npm run check:mutation` when your change is finished and all other checks pass. It runs the mutation tests of each script that changed since your branch left `main`, also when only its test file changed. This also counts when you deleted the test file, or renamed the script or its test file. Uncommitted changes count too. Most scripts need a few minutes, the largest about 15. When other mutation tests run on the same computer, they share its CPUs, and the check can take much longer.

The check measures all Node scripts when a `.js` file in `scripts/` or any file in `tools/tests/` changed. This also counts when you deleted or renamed the file. The check does not select single scripts, because the name of a Node test does not always say which scripts it tests. All of them together need a few minutes. A change to `package.json` or `package-lock.json` alone does not start them: when a new version of a package lowers a score, the [nightly run](#mutation-tests-of-the-node-scripts) shows it.

The check fails in two cases:

- The lines that you added or changed score below 80 %. Then it prints the survivors in these lines. Without this rule, new code without tests could pass in a large script that is otherwise well tested.
- The whole script scores below 80 %. Then it prints all survivors of the script.

Add tests for the survivors, and run the check again until it passes. To repeat it for one script only, use `npm run check:mutation -- <script>`, for example with `scripts/check-crap.js`.

When the remaining survivors leave the behavior of the mod or of the Node script unchanged, no test can bring the score to 80 %. Then commit your work, [add the results to the baseline](#baseline-of-the-mutation-scores), and explain the survivors there:

- **Your changed lines score below 80 %:** add `"harmless": "<why>"` to the line of each harmless survivor. The check then leaves it out of the score of your changed lines. The text stays when the survivor moves to another line, but not when its code changes.
- **The whole script scores below 80 %:** write into the `reason` of the entry why each survivor is harmless. The check then accepts the score in the baseline, but no lower one.

Commit the baseline, and run the check again until it passes.

A person must approve each new `harmless` text and each new `reason`. The job `Excuses for weak tests` lists them in a comment on the pull request and blocks the merge. After you checked that every reason is true, add the label `harmless-approved`. When the reasons change later, or a `reason` covers a lower score, the job removes the label. Agents never set this label.

Every pull request runs the same check on GitHub. Each changed Lua script has its own job. The job `Mutation tests of the Node scripts` measures all Node scripts, without Factorio, and runs only when the change needs them, by the rule above. The job `Mutation check` fails when one of these jobs fails, and the log of the failed job prints the survivors. Most jobs need a few minutes, the longest about 20.

On Windows without WSL the check cannot measure Lua scripts, because it needs a Linux Factorio. It reports each changed Lua script as `ERROR no result` and fails, but it still judges the Node scripts. For the Lua scripts, open the pull request as a draft, and use the check there.

### Baseline of the mutation scores

`tools/mutation-baseline.json` shows where tests are missing. For each Lua script it holds the score, the survivors, the commit that was measured, and in `timedOut` how many changes only ran into the time limit. The [mutation check](#mutation-check) uses only the entries with a `reason`. [mutation-baseline.js](../scripts/mutation-baseline.js) writes the results of new runs into it. The commands below work on Windows, WSL, and Linux.

**After you changed a script or its tests:** commit your work, run the mutation tests of the script, and add the results:

```bash
node scripts/mutation-baseline.js mutation-reports/squirrels-flee.json
```

This changes only the entry of that script. A Node script needs an entry only when you must excuse a survivor. Its results are in `mutation-reports-node/`. The command refuses results with uncommitted changes, because nobody could repeat such a run. To use a run on GitHub, download its results into a new folder with `gh run download <run id> -D <folder> -p "mutation-*"`, and give the command that folder.

**To measure every script on the same commit:**

1. Start one run for all scripts. GitHub runs at most 20 jobs at a time, so checks of pull requests may wait until it ends.

   ```bash
   gh workflow run mutation.yml --ref <branch> -f file=all
   ```

2. Find the id of the run with `gh run list --workflow mutation.yml`, and wait until the run ends. If jobs failed, repeat only those with `gh run rerun <run id> --failed`. They use the same commit again. GitHub stops a job after 350 minutes, and then it stores no results. Only as an exception, measure such a script on your own machine, on the same commit. Then write this into the `reason` of its entry by hand, because the entry does not show where the score comes from.
3. Download the results of the Lua scripts into a new folder, and update the baseline. The pattern leaves out the results of the Node scripts, which need no entry:

   ```bash
   gh run download <run id> -D mutation-reports/all -p "mutation-*"
   node scripts/mutation-baseline.js mutation-reports/all
   ```

The command prints the scripts that are not in the baseline yet, and the scripts below 80 % without a reason. Add tests for those scripts.

It also prints each script with changes that only ran into the time limit, the highest share first. These changes count as noticed, but they do not prove that a test noticed them. So the command shows the range of the score: the lower value counts them as survivors. When the lower value is below 80 % and the changes cannot cause an endless loop, measure the script again before you trust its score.

If useful tests cannot bring a script to 80 %, write the reason into its entry by hand:

```json
"reason": "The survivors change only the color of an effect."
```

Later updates keep the reason until the script reaches 80 %. If you rename a script, rename its key by hand before the next update. Otherwise the update removes the entry together with its reason.
