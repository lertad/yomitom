#!/bin/bash
# Packages Yomitom and installs it to /Applications. Your dictionaries and settings live
# elsewhere and are not touched. The app is not launched unless you pass --launch.
set -euo pipefail
cd "$(dirname "$0")/.."
target=/Applications/Yomitom.app

if [[ -e "$target" ]]; then
  id=$(defaults read "$target/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
  if [[ "$id" != me.lertad.yomitom ]]; then
    echo "$target is a different app ($id). Not replacing it." >&2
    exit 1
  fi
fi

scripts/package.sh
pid=$(pgrep -f "^$target/Contents/MacOS/Yomitom" || true)
if [[ -n "$pid" ]]; then
  # Asks politely: the app restores other apps' Accessibility state while quitting.
  kill -TERM $pid
  for _ in {1..50}; do kill -0 $pid 2>/dev/null || break; sleep 0.1; done
  if kill -0 $pid 2>/dev/null; then echo "Yomitom is still busy. Quit it and try again." >&2; exit 1; fi
fi
rm -rf "$target"
ditto dist/Yomitom.app "$target"
echo "Installed $target"
if [[ -n "$pid" || "${1:-}" == --launch ]]; then open -g "$target"; fi
