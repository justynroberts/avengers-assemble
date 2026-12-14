# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**Assemble**: a macOS menu bar app (Swift, AppKit, SwiftPM, no Xcode project). Left-click the icon and every
on-screen iTerm2 window is moved to a user-chosen monitor and tiled in an equal grid. Right-click
(or ⌃/⌥-click) opens the menu: target monitor, gap size, Open at Login, About, Quit.

## Commands

```bash
make help      # list targets
make test      # swift test — layout unit tests (single test: swift test --filter LayoutTests/testGridShapes)
make app       # release build → build/Assemble.app, codesigned
make run       # install to /Applications (kills running copy) and launch
make release V=1.0.1      # release dry run (build, notarise, verify; publishes nothing)
scripts/release.sh 1.0.1  # real release: tag + GitHub release with notarised DMG
```

Releases are local-only (see `RELEASING.md`): the Developer ID cert and `notarytool` keychain profile only
exist on this Mac. Never move this into CI. Never cut a release unless asked.

For development, `make app` signs with the first "Apple Development" identity in the keychain (override with `SIGN_ID=...`),
falling back to ad-hoc. A stable identity matters: macOS ties the Automation permission to the signature, so
ad-hoc builds re-prompt after every rebuild.

## Architecture

- `Sources/AssembleCore/Layout.swift` — pure grid maths, no AppKit, the only unit-tested code. Picks cols × rows
  by scoring cell squareness plus a penalty per empty cell; a short last row stretches to full width.
- `Sources/Assemble/ITerm.swift` — all iTerm control is `NSAppleScript` against bundle id `com.googlecode.iterm2`
  (list window ids skipping minimised, then `set bounds of window id N`). Bounds are set twice because moves
  between differently sized screens get clamped on the first try. Error -1743 = Automation permission denied.
- `Sources/Assemble/Displays.swift` — monitors are identified by **display UUID** (stable across replugging),
  not index or CGDirectDisplayID. Converts `NSScreen.visibleFrame` (bottom-left origin) to AppleScript's
  top-left-origin global coordinates using the primary screen's height.
- `Sources/Assemble/AppDelegate.swift` — status item, menu (rebuilt in `menuNeedsUpdate`), UserDefaults keys
  `targetDisplayUUID`, `targetDisplayName`, `gap`. No monitor chosen → main display.

## Gotchas

- Hardened runtime needs `Resources/Assemble.entitlements` (`automation.apple-events`) or every Apple Event
  fails silently/denied. `Info.plist` must keep `NSAppleEventsUsageDescription` and `LSUIElement`.
- iTerm windows in native full screen can't be moved by `bounds`; per-window `try` skips them.
- Open at Login uses `SMAppService.mainApp`, which only works from the installed bundle, not `swift run`.
