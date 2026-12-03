# Cleanup

A native macOS app (SwiftUI) that finds the stuff eating your disk — mostly developer leftovers — and clears it, on a schedule if you like.

## What it finds

| Category | Examples | Auto-clean? |
|---|---|---|
| Project dependencies | `node_modules`, `Pods`, `vendor` | ✅ if stale |
| Build outputs | `ios/build`, `android/build`, Flutter `build`, `.next`, `.dart_tool`, `.expo`, `.gradle` | ✅ if stale |
| Xcode | DerivedData, iOS DeviceSupport, simulator caches | ✅ |
| Old Gradle versions | `~/.gradle/caches/<old version>`, old wrappers | ✅ |
| Package caches | npm, Homebrew, CocoaPods, Yarn, pnpm, pip | ✅ |
| App caches | big folders in `~/Library/Caches` | ❌ asks |
| Downloads | installers/archives and big files | ❌ asks |
| Android emulators | `~/.android/avd/*.avd` | ❌ asks |

A folder only counts if the files next to it prove it is rebuildable (`node_modules` needs a `package.json`, `build` needs a `pubspec.yaml`, `build.gradle`, an Xcode project…).

## Safety

- **Everything goes to the Trash**, never straight to deletion — you can put anything back.
- **Tools you use are protected**: any folder on your `PATH` (e.g. `~/develop/flutter`) is never scanned or removed.
- Sizes are counted like `du` (hard links once), so the numbers are honest.
- "Stale" = the project hasn't been touched for N days (30 by default).

## Schedule

Settings → *Check on a set date*: daily, weekly (pick the day) or monthly, at an hour you choose. It installs a LaunchAgent (`~/Library/LaunchAgents/com.olateju.cleanup.scheduled.plist`) that runs `Cleanup --scheduled`:

- **Ask me first** — scans and sends a notification; you review and clean in the app.
- **Clean automatically** — moves stale, rebuildable things to the Trash and tells you how much was freed. Downloads, app caches and emulators are never touched automatically.

## Build

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project Cleanup.xcodeproj -scheme Cleanup -configuration Release -derivedDataPath build/dd build
open build/dd/Build/Products/Release/Cleanup.app
```

From Terminal, `Cleanup.app/Contents/MacOS/Cleanup --scan-report` prints what it would find without changing anything.

Requires macOS 15+.
