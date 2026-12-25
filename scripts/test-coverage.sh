#!/usr/bin/env bash
# Runs all runtime tests and writes line coverage to ../.factorio-test/script-output/lcov.info.
# The tests take about three times as long as in a normal run.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LCOV="$ROOT_DIR/../.factorio-test/script-output/lcov.info"

rm -f "$LCOV"
# These arguments replace the ones in factorio-test.json, so repeat that one here.
bash "$ROOT_DIR/scripts/test-factorio.sh" run \
  --factorio-args=--check-unused-prototype-data \
  --factorio-args=--enable-unsafe-lua-debug-api

if [[ ! -s "$LCOV" ]]; then
  echo "Error: the test run wrote no coverage to $LCOV" >&2
  exit 1
fi
