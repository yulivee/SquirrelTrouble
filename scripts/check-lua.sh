#!/usr/bin/env bash
# Checks the Lua code without the game: `check-lua.sh lint` or `check-lua.sh types`.
#
# It fails on any finding, or when a check could not run.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE_DIR="$ROOT_DIR/node_modules/.cache/lua-checks"

FACTORIO_VERSION=2.1.28
LUACHECK_VERSION=1.2.0
LUACHECK_SHA256=d68da17fca0697d9e2fb04201f3884abd259fa558b3a449bccaed47f1390defc
LUALS_VERSION=3.19.4
LUALS_SHA256=a43117ea088ff99c5b312e57c2d491d5fe4d31c9014550778d95aee1e356a558

if [[ "$(uname -sm)" != "Linux x86_64" ]]; then
  echo "Error: this script downloads tools for Linux x86_64 (WSL works)" >&2
  exit 1
fi

cd "$ROOT_DIR"
mkdir -p "$CACHE_DIR"

# download <url> <target> [sha256]
download() {
  if [[ -f "$2" ]]; then return; fi
  echo "Downloading $1" >&2
  curl -sSfL --retry 3 -o "$2.part" "$1"
  if [[ -n "${3:-}" ]]; then
    echo "$3  $2.part" | sha256sum --check --quiet
  fi
  mv "$2.part" "$2"
}

# Reads `file:line:column: message` lines. On GitHub, each one becomes an error on that line.
report() {
  local count=0 line
  while IFS= read -r line; do
    count=$((count + 1))
    if [[ -n "${GITHUB_ACTIONS:-}" && "$line" =~ ^([^:]+):([0-9]+):([0-9]+):\ (.*)$ ]]; then
      echo "::error file=${BASH_REMATCH[1]},line=${BASH_REMATCH[2]},col=${BASH_REMATCH[3]}::${BASH_REMATCH[4]//%/%25}"
    else
      echo "$line"
    fi
  done
  echo "$1: $count finding(s)"
  [[ $count -eq 0 ]]
}

lint() {
  local luacheck="$CACHE_DIR/luacheck-$LUACHECK_VERSION" output status=0
  download "https://github.com/lunarmodules/luacheck/releases/download/v$LUACHECK_VERSION/luacheck" \
    "$luacheck" "$LUACHECK_SHA256"
  chmod +x "$luacheck"

  # Exit code 1 means findings only; 2 and higher mean syntax errors or a failed run.
  # A binary that cannot start, for example because of an old glibc, also exits with 1, but prints no findings.
  output="$("$luacheck" squirrel_madness --formatter plain --codes)" || status=$?
  if [[ $status -gt 1 || ($status -eq 1 && -z "$output") ]]; then
    echo "$output" >&2
    exit "$status"
  fi
  printf '%s' "${output:+$output$'\n'}" | report luacheck
}

types() {
  local luals="$CACHE_DIR/luals-$LUALS_VERSION" api="$CACHE_DIR/api-$FACTORIO_VERSION" work name
  if [[ ! -d "$luals" ]]; then
    name="lua-language-server-$LUALS_VERSION-linux-x64.tar.gz"
    download "https://github.com/LuaLS/lua-language-server/releases/download/$LUALS_VERSION/$name" \
      "$CACHE_DIR/$name" "$LUALS_SHA256"
    rm -rf "$luals.part"
    mkdir "$luals.part"
    tar -xzf "$CACHE_DIR/$name" -C "$luals.part"
    mv "$luals.part" "$luals"
  fi

  mkdir -p "$api"
  for name in runtime-api prototype-api; do
    download "https://lua-api.factorio.com/$FACTORIO_VERSION/$name.json" "$api/$name.json"
  done

  work="$(mktemp -d)"
  trap "rm -rf '$work'" EXIT
  node node_modules/factoriomod-debug/dist/fmtk-cli.js luals-addon -d "$api/runtime-api.json" -p "$api/prototype-api.json" \
    "$work/addon" > "$work/fmtk.log" || { cat "$work/fmtk.log" >&2; exit 1; }

  # missing-fields and need-check-nil mostly report code that is correct in this mod.
  cat > "$work/luarc.json" <<JSON
{
  "runtime.version": "Lua 5.2",
  "runtime.path": ["?.lua"],
  "runtime.builtin": {"io": "disable", "os": "disable", "coroutine": "disable"},
  "runtime.plugin": "$work/addon/factorio/plugin.lua",
  "workspace.library": ["$work/addon/factorio/library"],
  "workspace.checkThirdParty": false,
  "workspace.ignoreDir": ["tests"],
  "diagnostics.disable": ["lowercase-global", "missing-fields", "need-check-nil"]
}
JSON

  # The exit code does not tell findings from a crash, so rely on the closing line and the report.
  "$luals/bin/lua-language-server" --check="$ROOT_DIR/squirrel_madness" --checklevel=Warning \
    --configpath="$work/luarc.json" --logpath="$work/log" --metapath="$work/meta" \
    --check_format=json --check_out_path="$work/check.json" > "$work/luals.log" 2>&1 || true
  if ! grep -q 'Diagnosis complete' "$work/luals.log"; then
    cat "$work/luals.log" >&2
    exit 1
  fi

  node -e '
    const fs = require("fs"), path = require("path"), {fileURLToPath} = require("url");
    const [report, root] = process.argv.slice(1);
    const files = fs.existsSync(report) ? JSON.parse(fs.readFileSync(report, "utf8")) : {};
    for (const [uri, findings] of Object.entries(files)) {
      const file = path.relative(root, fileURLToPath(uri));
      for (const {range, code, message} of findings) {
        const {line, character} = range.start;
        console.log(`${file}:${line + 1}:${character + 1}: (${code}) ${message.split("\n")[0]}`);
      }
    }
  ' "$work/check.json" "$ROOT_DIR" | report "type check"
}

case "${1:-}" in
  lint) lint ;;
  types) types ;;
  *) echo "Usage: check-lua.sh lint|types" >&2; exit 1 ;;
esac
