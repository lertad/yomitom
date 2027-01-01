#!/bin/bash
# Builds and signs dist/Yomitom.app.
#
# Signing with the same identity every time is what lets macOS keep the Accessibility and
# Screen Recording grants across updates. Ad hoc signing ("-") would lose them each build.
# Set YOMITOM_SIGN_IDENTITY to choose another identity.
set -euo pipefail
cd "$(dirname "$0")/.."

identity="${YOMITOM_SIGN_IDENTITY:-$(security find-identity -v -p codesigning |
  awk '/Developer ID Application|Apple Development/ { print $2; exit }')}"
if [[ -z "$identity" ]]; then
  echo "No signing identity found. Set YOMITOM_SIGN_IDENTITY, or use '-' for a throwaway build." >&2
  exit 1
fi

swift build -c release --product Yomitom
app=dist/Yomitom.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Yomitom" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/Credits.html LICENSE "$app/Contents/Resources/"
# Makes the light, dark and tinted icons, and a plain one for older systems.
if ! log=$(xcrun actool Resources/AppIcon.icon --compile "$app/Contents/Resources" --app-icon AppIcon \
  --output-partial-info-plist "$(mktemp -d)/icon.plist" --platform macosx \
  --minimum-deployment-target 14.0 2>&1) || [[ ! -f "$app/Contents/Resources/Assets.car" ]]; then
  echo "$log" >&2
  echo "Could not build the icon. It needs Xcode 26 or later." >&2
  exit 1
fi
cp -R Resources/Web Resources/EDRDG "$app/Contents/Resources/"
# Local symbols carry build paths, which include the user name.
strip -S -x "$app/Contents/MacOS/Yomitom"

plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD)" "$app/Contents/Info.plist"
codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app ($(du -sh "$app" | cut -f1 | tr -d ' '))"
