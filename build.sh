#!/bin/zsh
# Builds and signs Perch.app. Signing with a real identity keeps the macOS permissions across rebuilds.
set -e
cd "${0:A:h}"
ID=$(security find-identity -v -p codesigning | awk '/^ *1\)/{print $2}')
mkdir -p Perch.app/Contents/MacOS Perch.app/Contents/Resources
cp Info.plist Perch.app/Contents/Info.plist
cp Perch.icns Perch.app/Contents/Resources/Perch.icns
swiftc -O -wmo -swift-version 5 -target arm64-apple-macos26.0 Sources/*.swift -o Perch.app/Contents/MacOS/perch
codesign --force --options runtime --entitlements perch.entitlements --timestamp=none --sign "${ID:--}" Perch.app
codesign --verify --strict Perch.app
echo "built Perch.app (${ID:+signed with your identity}${ID:-ad hoc})" | sed -E 's/[0-9A-F]{40}//'
