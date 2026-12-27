#!/bin/bash
# PROTOTYPE for issue #164: runs one test command alone on this machine and keeps its log.
# Usage: P164_LOCK=<dir> P164_OUT=<dir> bash scripts/prototype-164-run.sh <log name> <arguments of test-factorio.js>
# A graphics test run leaves its window open, so this script closes the window after the last test.
name=$1; shift
log=../.factorio-test/factorio-current.log
until mkdir "$P164_LOCK" 2>/dev/null; do sleep 1; done
config=../.factorio-test/config.ini
cp "$config" "$P164_OUT/config.ini.bak" 2>/dev/null
trap 'cp "$P164_OUT/config.ini.bak" "$config"; rmdir "$P164_LOCK"' EXIT
while tasklist | grep -qi '^factorio'; do sleep 3; done
rm -f "$log"
# With v-sync, the hardware waits and clocks down, which spoils the times of a frame.
if [[ " $* " == *--output-perf-stats* ]]; then printf "\n[graphics]\nv-sync=false\n" >>"$config"; fi
node scripts/test-factorio.js "$@" >"$P164_OUT/$name.out" 2>&1 &
runner=$!
while kill -0 $runner 2>/dev/null; do
  if [[ " $* " == *" -g "* ]] && grep -q "Test run finished" "$log" 2>/dev/null; then
    sleep 5
    # Only the Factorio that uses the data directory of this worktree, which the lock protects.
    powershell.exe -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='factorio.exe'\" | Where-Object { \$_.CommandLine -like '*worktrees\\.factorio-test*' } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force }"
    break
  fi
  sleep 1
done
wait $runner
echo "$name exit $?"
cp "$log" "$P164_OUT/$name.log"
