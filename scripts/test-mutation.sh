#!/usr/bin/env bash
# Mutation test: changes one Lua file in many small ways and checks that the tests notice.
#
#   test-mutation.sh <lua file> <test filter>
#   test-mutation.sh squirrel_madness/scripts/regions/math.lua regions.math
#
# The filter (a Lua pattern without spaces) selects the tests that run for each change.
# It needs the Linux version of Factorio in FACTORIO_PATH. Your working files stay unchanged.
set -euo pipefail

LMUT_VERSION=0.0.7
LMUT_SHA256=344f97605d7c4522a431e164408bb59147f1428d0f94c1aea4944895ba88f3f6

# lua-mutation-test calls this for each change, in a copy of the repository.
if [[ "${1:-}" == "--run-tests" ]]; then
  data="$(mktemp -d)"
  trap 'rm -rf "$data"' EXIT
  mkdir "$data/mods"
  cp tools/factorio-test/*.zip "$data/mods/"
  node node_modules/factorio-test-cli/cli.js run --factorio-path "$FACTORIO_PATH" \
    --data-directory "$data" --no-output-file --bail 1 "$2" | tee "$data/output.txt"
  if grep -q ' 0 passed' "$data/output.txt"; then
    echo "Error: no test passed. Does the filter \"$2\" match a test?" >&2
    exit 1
  fi
  exit
fi

if [[ $# -ne 2 ]]; then
  echo "Usage: test-mutation.sh <lua file> <test filter>" >&2
  exit 1
fi
if [[ ! -x "${FACTORIO_PATH:-}" || "$FACTORIO_PATH" == *.exe ]]; then
  echo "Error: set FACTORIO_PATH to a Linux Factorio binary" >&2
  exit 1
fi

cd "$(dirname "${BASH_SOURCE[0]}")/.."
cache="node_modules/.cache/lua-mutation-test-$LMUT_VERSION"
if [[ ! -d "$cache" ]]; then
  mkdir -p "$cache.part"
  curl -sSfL --retry 3 -o "$cache.part/lmut.tar.gz" \
    "https://github.com/lua-mutation-test/lua-mutation-test/releases/download/v$LMUT_VERSION/lua-mutation-test-x86_64-unknown-linux-gnu.tar.gz"
  echo "$LMUT_SHA256  $cache.part/lmut.tar.gz" | sha256sum --check --quiet
  tar -xzf "$cache.part/lmut.tar.gz" -C "$cache.part"
  mv "$cache.part" "$cache"
fi

config="$cache/config.toml"
cat > "$config" <<TOML
source_globs = ["$1"]
test_globs = ["squirrel_madness/tests/**/*_test.lua"]
TOML

# The tool leaves its copies of the repository behind. Its cache does not notice changed tests.
TMPDIR="$(mktemp -d)"
export TMPDIR
trap 'rm -rf "$TMPDIR" .lua-mutation-test' EXIT

# Exit code 1 means that tests missed a change. That is a result, not an error.
status=0
"$cache/lua-mutation-test" --config "$config" run . --test-command "bash scripts/test-mutation.sh --run-tests $2" \
  --timeout 60 --workers "${WORKERS:-4}" --report-format html --report-output mutation-report.html || status=$?
[[ $status -le 1 ]]
