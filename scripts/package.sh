#!/usr/bin/env bash
# Build dist/PilsnerPatrol-<version>.zip (the addon folder, with the licence and readme).
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-$(grep -oP '(?<=## Version: ).*' PilsnerPatrol/PilsnerPatrol.toc | tr -d '\r')}"
./check.sh >/dev/null
mkdir -p dist
out="dist/PilsnerPatrol-$version.zip"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -r PilsnerPatrol "$stage/PilsnerPatrol"
cp LICENSE README.md "$stage/PilsnerPatrol/"
rm -f "$out"
(cd "$stage" && zip -qr - PilsnerPatrol) > "$out"
echo "$out"
