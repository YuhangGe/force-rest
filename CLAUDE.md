# CLAUDE.md

## Build & Run

- Open `ForceRest.xcodeproj` in Xcode 27.1; build with `Cmd+B`, run with `Cmd+R`.
- Uses the bundled Swift 6.4 compiler in Swift 6 language mode with complete concurrency checking.
- macOS deployment target is 12.0. No external dependencies.
- The project uses a synchronized `ForceRest/` folder (object version 77); new source files are included automatically. `Info.plist` is excluded from resource membership.
- CLI build: `xcodebuild -project ForceRest.xcodeproj -scheme ForceRest -configuration Debug CODE_SIGNING_ALLOWED=NO build`.
- Regression checks: `sh Tests/run.sh`. These compile production scheduling and capture code with fake display operations; they never capture real screens.

## Architecture

- `ForceRest/main.swift` guards against duplicate instances and runs `NSApplication` with `AppDelegate`.
- `AppDelegate` is isolated to the main actor. It owns a one-second timer in the main run loop's common modes, handles sleep/wake/termination, and draws the countdown with CoreText.
- `RestSchedule` selects breaks by wall time: minute 57 → 180 seconds; 15/45 → 30 seconds; 28 → 120 seconds. It records the complete minute interval only after successful capture. A monotonic uptime deadline measures the countdown, so missed callbacks do not accumulate extra rest time.
- `DisplayCapture` acquires all displays and obtains drawing contexts for all active displays, with the main display first. If context acquisition fails, it immediately releases the displays. Acquisition failures are logged and may retry on the next timer tick. `release()` is idempotent.
- Each break starts with opaque black backgrounds on all displays. The AppKit local key monitor consumes key down/up events during a break; Escape (key code 53) switches backgrounds to transparent and immediately redraws the countdown. It never releases capture or changes the schedule. Each later break resets the background to black. Regression checks render into two memory bitmap contexts to verify both background modes without capturing real screens.
- On sleep or normal application termination, the timer stops and the display is released. Wake restarts the timer; ending a break preserves its minute identity to avoid repeating a short break in the same minute.
- The overlay uses a red (`#D32029`, 80% alpha) 26pt hint and 76pt countdown near the bottom right. Each countdown character has a separate fixed slot.
- `LSUIElement = true` keeps the app out of the Dock.
