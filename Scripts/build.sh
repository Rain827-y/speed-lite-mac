#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
configuration="${1:-Release}"
xcodebuild -project SpeedLite.xcodeproj -scheme SpeedLite -configuration "$configuration" \
  -destination 'generic/platform=macOS' -derivedDataPath "$PWD/.build/Xcode" build
mkdir -p build
app="$PWD/build/SpeedLite.app"
ditto ".build/Xcode/Build/Products/$configuration/SpeedLite.app" "$app"
codesign --verify --strict --deep "$app"
echo "Built $app"
