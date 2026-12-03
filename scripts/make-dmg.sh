#!/bin/sh
# Build a Release app and pack it into build/Cleanup-<version>.dmg
set -e
cd "$(dirname "$0")/.."
VERSION=$(grep MARKETING_VERSION project.yml | sed 's/.*"\(.*\)"/\1/')
xcodegen generate
xcodebuild -project Cleanup.xcodeproj -scheme Cleanup -configuration Release -derivedDataPath build/dd build -quiet
rm -rf build/dmg && mkdir -p build/dmg
cp -R build/dd/Build/Products/Release/Cleanup.app build/dmg/
codesign --force --deep -s - build/dmg/Cleanup.app
ln -s /Applications build/dmg/Applications
hdiutil create -volname Cleanup -srcfolder build/dmg -ov -format UDZO "build/Cleanup-$VERSION.dmg"
echo "Built build/Cleanup-$VERSION.dmg"
