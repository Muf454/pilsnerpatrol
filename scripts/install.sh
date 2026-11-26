#!/usr/bin/env bash
# Copy the addon into the game's AddOns folder. The saved data (WTF/.../SavedVariables) is
# not touched. Another folder: scripts/install.sh "/path/to/Interface/AddOns"
set -euo pipefail
cd "$(dirname "$0")/.."
target="${1:-$HOME/Games/World of Warcraft/_forever_/Interface/AddOns}"
[[ -d "$target" ]] || { echo "no such folder: $target" >&2; exit 1; }
rm -rf "$target/PilsnerPatrol"
cp -r PilsnerPatrol "$target/PilsnerPatrol"
echo "installed PilsnerPatrol $(grep -oP '(?<=## Version: ).*' PilsnerPatrol/PilsnerPatrol.toc) into $target (/reload in game)"
