#!/bin/bash
# PROTOTYPE for issue #164: runs a benchmark option of Factorio on a save of the prototype test.
# Usage: bash scripts/prototype-164-bench.sh <log name> <benchmark option> <save name> [more Factorio options]
name=$1 mode=$2 save=$3; shift 3
file=$(cygpath -m "$PWD/../.factorio-test/saves/_autosave-p164-$save.zip")
args=()
for value in "$mode" "$file" --disable-audio "$@"; do args+=("--factorio-args=$value"); done
bash scripts/prototype-164-run.sh "$name" run -g --no-auto-start -v "${args[@]}"
