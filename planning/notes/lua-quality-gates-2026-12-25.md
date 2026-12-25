# Lua counterparts of Stryker.NET and crap4dotnet (2026-12-25)

Question: which tools give this mod mutation testing and a CRAP gate?

Update, same day: coverage, the CRAP check, and a mutation test script are now in the repository, see [docs/quality-gates.md](../../docs/quality-gates.md). The trial of `lmut` corrected two points below:

- The tests take most of the time, not the start of Factorio. With only the matching tests, 212 mutants of `scripts/regions/math.lua` took 89 s with 6 workers. 202 were killed and 10 survived.
- The CRAP limit is 15, not 30 as proposed below.
- The CRAP check does not use lizard, because that needs Python. It counts the complexity itself with `luaparse`, with the same result for all 458 functions.
- Parallel workers do work: the script gives each run its own data directory.

## Result

- **Mutation testing:** [lua-mutation-test](https://github.com/lua-mutation-test/lua-mutation-test) (`lmut`) is the best match for Stryker.NET. It is young and needs a wrapper to work with Factorio.
- **CRAP:** no ready tool fits. The parts exist: [lizard](https://github.com/terryyin/lizard) for complexity, and a debug hook in Factorio for coverage. A small script must join them.

## Mutation testing

| Tool | State | Fit |
|---|---|---|
| [lua-mutation-test](https://github.com/lua-mutation-test/lua-mutation-test) | v0.0.7 (2026-09-24), Apache-2.0, 1 star, last push 2026-12-22 | Best. Any test command, diff mode, shards, result cache, HTML and Stryker report formats, [GitHub Action](https://github.com/lua-mutation-test/lua-mutation-test-action) with `fail-under` |
| [mutate4lua](https://github.com/qinyuanj/mutate4lua) | Port of `mutate4java`, last push 2026-10-08, no license file, docs in Chinese | Possible through `--test-command`. That option turns off its coverage filter. It writes a manifest comment into each source file |
| [universalmutator](https://github.com/agroce/universalmutator) | 175 stars, last push 2026-05-20 | Fallback. Text rules, no Lua rule file |
| [Prosody test_mutants](https://prosody.im/doc/developers/mutation_testing) | Script in the Prosody repository | No. Made for `busted` and the Prosody layout |
| [luamut](https://luarocks.org/modules/ligurio/luamut) | Development version from 3 years ago | No. Its GitHub repository returns 404 |

### Limits of `lmut` for this repository

From its [runner source](https://github.com/lua-mutation-test/lua-mutation-test/blob/main/src/runner.rs) and our test script. We did not run `lmut`.

- Each worker copies the whole project to `/tmp/lmt-runner-<n>`. `factorio-test.json` uses `../.factorio-test`, so all workers would share `/tmp/.factorio-test`. Use one worker, or a wrapper that gives each copy its own data directory.
- That data directory must contain the FactorioTest mod. The CI job already copies it from `tools/factorio-test/`.
- The local setup starts the Windows `factorio.exe` through `cmd.exe` in the project folder. A copy in the Linux `/tmp` probably does not work there. Linux with headless Factorio, as in CI, is the safer place.
- It has no coverage filter: it also tests mutants on lines that no test reaches.
- Each mutant starts Factorio. The full test step takes 17 s in CI, so 100 mutants take about 28 minutes with one worker. Use `--changed-since origin/main` for pull requests and `--shard` for full runs.

## CRAP

| Tool | Gives | Fit |
|---|---|---|
| [lizard](https://github.com/terryyin/lizard) | Cyclomatic complexity, and cognitive complexity with `-Ecognitive`. 2638 stars, last push 2026-12-24 | Works on our code without changes (tested with 1.26.2) |
| luacheck, already in use | Cyclomatic complexity gate: `--max-cyclomatic-complexity <n>` | Works now, no new tool |
| [crap4lua](https://github.com/qinyuanj/crap4lua) | CRAP report and gate from a luacov report. The rockspec says MIT, but there is no license file. Docs in Chinese | Possible if we write a luacov-format report. Needs Lua 5.4, luacheck and luacov as LuaRocks packages |
| [LuaCov](https://github.com/lunarmodules/luacov) | Standard Lua line coverage | Not directly. It needs `io`, which [Factorio removes](https://lua-api.factorio.com/2.1.28/auxiliary/libraries.html) |
| [factorio-coverage](https://github.com/justarandomgeek/factorio-coverage) | Coverage mod that writes LCOV, MIT | Last push 2019, for Factorio 0.17. Useful as an example |

### Coverage works in Factorio 2.1

By default Factorio offers only `debug.getinfo` and `debug.traceback` ([docs](https://lua-api.factorio.com/2.1.28/auxiliary/libraries.html)). The option [`--enable-unsafe-lua-debug-api`](https://wiki.factorio.com/Command_line_parameters) enables the rest, including `debug.sethook`.

A temporary test confirmed this, and is removed again:

- The hook recorded lines in 38 files under `squirrel_madness/scripts/` while only the feeder tests ran.
- `getinfo(f, "L").activelines` gives the executable lines of a function. `feeders.sync_registered` had 16 of 19 lines covered.
- All 322 tests also pass with the hook. The sum of the test times rises from 29.7 s to 92.5 s, about three times.

## Complexity today

lizard and luacheck both report 18 functions above 15. The highest:

| Function | Cyclomatic complexity |
|---|---|
| `squirrel_selection.refresh` (`scripts/selection/squirrel.lua:160`) | 43 |
| `storage_lib.ensure` (`scripts/storage.lua:3`) | 38 |
| `squirrels.on_tick` (`scripts/squirrels/module.lua:873`) | 30 |

With full coverage, CRAP equals the complexity. A CRAP limit of 30 therefore fails for the first two functions even with perfect tests, so the gate needs a baseline, as in crap4dotnet.

## Recommendation

1. Add coverage: a hook that is active only in a coverage run and writes LCOV.
2. Add a small CRAP script that joins LCOV with the lizard output, with a limit of 30 and a baseline file.
3. Try `lmut` on one small module in Linux CI. Make it a gate only if the results are stable.
