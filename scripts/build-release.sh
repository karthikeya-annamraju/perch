#!/bin/sh
# Runs the tests, then builds dist/Perch.zip. Publishes nothing.
set -eu
cd "$(dirname "$0")/.."

xcodebuild -project Perch.xcodeproj -scheme Perch -derivedDataPath build -quiet test
xcodebuild -project Perch.xcodeproj -scheme Perch -derivedDataPath build -quiet -configuration Release \
    -destination 'generic/platform=macOS' ARCHS=arm64 build

app=build/Build/Products/Release/Perch.app
codesign --verify --deep --strict "$app"
mkdir -p dist
rm -f dist/Perch.zip
ditto -c -k --keepParent "$app" dist/Perch.zip
echo "dist/Perch.zip is version $(defaults read "$PWD/$app/Contents/Info" CFBundleShortVersionString)"
