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
EMMYLUA_VERSION=0.25.1
EMMYLUA_SHA256=e4a700af4921e2d908e2f7299eaa86e3e1b3b265e27225ab33c7eb03ebc2187d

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
  local emmylua="$CACHE_DIR/emmylua_check-$EMMYLUA_VERSION" api="$CACHE_DIR/api-$FACTORIO_VERSION" work name status=0
  if [[ ! -f "$emmylua" ]]; then
    download "https://github.com/EmmyLuaLs/emmylua-analyzer-rust/releases/download/$EMMYLUA_VERSION/emmylua_check-linux-x64-glibc.2.17.tar.gz" \
      "$emmylua.tar.gz" "$EMMYLUA_SHA256"
    tar -xzOf "$emmylua.tar.gz" ./emmylua_check > "$emmylua.part"
    chmod +x "$emmylua.part"
    mv "$emmylua.part" "$emmylua"
  fi

  mkdir -p "$api"
  for name in runtime-api prototype-api; do
    download "https://lua-api.factorio.com/$FACTORIO_VERSION/$name.json" "$api/$name.json"
  done

  work="$(mktemp -d)"
  trap "rm -rf '$work'" EXIT
  node node_modules/factoriomod-debug/dist/fmtk-cli.js luals-addon -d "$api/runtime-api.json" -p "$api/prototype-api.json" \
    "$work/addon" > "$work/fmtk.log" || { cat "$work/fmtk.log" >&2; exit 1; }

  # Stands in for the .luarc.json that the Factorio extension generates for the editor.
  cat > "$work/luarc.json" <<JSON
{
  "runtime": {"version": "Lua5.2", "requirePattern": ["?", "?.lua"]},
  "workspace": {"library": ["$work/addon/factorio/library"]},
  "diagnostics": {"disable": ["unnecessary-if"]}
}
JSON

  # Exit code 1 can mean findings or a failed run, so a failed run is one that wrote no report.
  "$emmylua" "$ROOT_DIR" --config "$work/luarc.json,$ROOT_DIR/.emmyrc.json" \
    --output-format json --output "$work/check.json" > "$work/emmylua.log" 2>&1 || status=$?
  if [[ $status -gt 1 || ! -s "$work/check.json" ]]; then
    cat "$work/emmylua.log" >&2
    exit 1
  fi

  node -e '
    const fs = require("fs"), path = require("path");
    const [report, root] = process.argv.slice(1);
    // Only the scripts and prototypes need complete annotations, and .emmyrc.json cannot limit a rule to folders.
    const tests = path.join(root, "squirrel_madness", "tests") + path.sep;
    for (const {file, diagnostics} of JSON.parse(fs.readFileSync(report, "utf8"))) {
      for (const {range, code, message} of diagnostics) {
        if (code === "incomplete-signature-doc" && file.startsWith(tests)) continue;
        const {line, character} = range.start;
        console.log(`${path.relative(root, file)}:${line + 1}:${character + 1}: (${code}) ${message.split("\n")[0]}`);
      }
    }
  ' "$work/check.json" "$ROOT_DIR" | report "type check"
}

case "${1:-}" in
  lint) lint ;;
  types) types ;;
  *) echo "Usage: check-lua.sh lint|types" >&2; exit 1 ;;
esac
