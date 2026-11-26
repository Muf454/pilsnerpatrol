#!/usr/bin/env bash
# Syntax-check every Lua file, then run the tests. Needs lua5.1 and luac5.1.
set -euo pipefail
cd "$(dirname "$0")"
for tool in lua5.1 luac5.1; do
  command -v "$tool" >/dev/null || { echo "$tool is not installed" >&2; exit 1; }
done
for file in PilsnerPatrol/*.lua test/*.lua; do
  luac5.1 -p "$file"
done
# Every file the toc lists exists, and every Lua file in the folder is listed.
while read -r line; do
  line="${line%$'\r'}"
  [[ "$line" == *.lua ]] && [[ ! -f "PilsnerPatrol/$line" ]] && { echo "toc lists a missing file: $line" >&2; exit 1; }
done < PilsnerPatrol/PilsnerPatrol.toc
for file in PilsnerPatrol/*.lua; do
  grep -qx "$(basename "$file")" PilsnerPatrol/PilsnerPatrol.toc || { echo "not in the toc: $file" >&2; exit 1; }
done
echo "syntax ok"
lua5.1 test/run.lua
