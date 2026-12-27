#!/bin/bash
# PROTOTYPE for issue #164: all benchmarks in turns, so that a slow phase of the machine hits every case.
# Usage: P164_LOCK=<dir> P164_OUT=<dir> bash scripts/prototype-164-all.sh update|frame <passes>
cases="plain-0 plain-100 drawn-100 plain-500 drawn-500 plain-2000 drawn-2000 plain-10000 drawn-10000 away-plain-10000 away-drawn-10000 tracked-plain-2000 tracked-drawn-2000"
for pass in $(seq "$2"); do
  for case in $(shuf -e $cases); do
    if [ "$1" = update ]; then
      bash scripts/prototype-164-bench.sh "update-$case-$pass" --benchmark "$case" --benchmark-ticks 2000 --benchmark-runs 3
    elif [[ $case != tracked* ]]; then
      bash scripts/prototype-164-bench.sh "frame-$case-$pass" --benchmark-graphics "$case" --benchmark-ticks 600 \
        --window-size 1600x900 --output-perf-stats "$P164_OUT/frame-$case-$pass.csv"
    fi
  done
done
