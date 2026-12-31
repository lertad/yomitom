#!/bin/bash
# Draws every window and the popup to dist/snapshots without showing anything on screen.
# Uses a copy of a dictionary database, never the live one.
# Usage: scripts/snapshots.sh <database>    (create one with yomitom-dev import)
set -euo pipefail
database=$(realpath "${1:?Give a dictionary database, see the README}")
cd "$(dirname "$0")/.."
swift build --product Yomitom
"$(swift build --show-bin-path)/Yomitom" --snapshots dist/snapshots "$database"
