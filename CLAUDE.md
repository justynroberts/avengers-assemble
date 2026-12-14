# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**Assemble**: a macOS menu bar app (Swift, AppKit, SwiftPM, no Xcode project). Left-click the icon and every
window of a chosen app (default iTerm2, or "Frontmost App") is moved to a chosen monitor and tiled in an
equal grid. Right-click (or ⌃/⌥-click) opens the menu: app, target monitor, gap size, Open at Login, About, Quit.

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

`make app` signs with the same Developer ID as releases (falling back to Apple Development, then ad-hoc;
override with `SIGN_ID=...`). A stable identity matters: macOS ties the Accessibility permission to the signature, so
ad-hoc builds re-prompt after every rebuild.

## Architecture

- `Sources/AssembleCore/Layout.swift` — pure grid maths, no AppKit, the only unit-tested code. Picks cols × rows
  by scoring cell squareness plus a penalty per empty cell; a short last row stretches to full width.
- `Sources/Assemble/Windows.swift` — moves windows of **any** app through the Accessibility API (AXUIElement):
  standard windows only (full-screen skipped). Minimised windows are restored, then tiled after 0.6s because
  they ignore moves while animating out of the Dock. Size → position → size, because the first resize gets
  clamped by the screen the window leaves. `AXEnhancedUserInterface` (Chrome, Electron) is switched off during
  moves, or they animate and drop them. Only windows on the current Space are visible to AX (minimised ones are always listed).
- `Sources/Assemble/Displays.swift` — monitors are identified by **display UUID** (stable across replugging),
  not index or CGDirectDisplayID. Converts `NSScreen.visibleFrame` (bottom-left origin) to AppleScript's
  top-left-origin global coordinates using the primary screen's height.
- `Sources/Assemble/Updater.swift` — self-update from GitHub `releases/latest` (repo slug in Info.plist key
  `AssembleUpdateRepo`; the repo must be public or the API 404s). Downloads the .dmg, mounts it, and installs
  only if the app passes a code requirement pinning bundle ID + Developer ID + the **running copy's own team
  ID**, and `spctl` accepts it; then swaps with `replaceItemAt` beside the current bundle and relaunches.
  Checks 5s after launch and daily; prompts once per version, then offers it in the menu.
- `Sources/Assemble/AppDelegate.swift` — status item, menu (rebuilt in `menuNeedsUpdate`), UserDefaults keys
  `targetDisplayUUID`, `targetDisplayName`, `targetAppBundleID` (`frontmost` = sentinel), `targetAppName`, `gap`. No monitor chosen → main display.

## Gotchas

- Accessibility permission (TCC) is tied to the designated requirement of the signature. A build signed with a
  different identity (Apple Development vs Developer ID) leaves Settings showing Assemble "on" while
  `AXIsProcessTrusted()` is false — the entry is stale. Fix: `tccutil reset Accessibility com.fintonlabs.assemble`
  (also the "Reset Permission" button in the app's prompt), then grant once. That's why local builds sign with
  Developer ID too.
- Clicking the status item doesn't activate Assemble (`LSUIElement`), so `frontmostApplication` is still the
  app the user was in — that's what makes "Frontmost App" work.
- Open at Login uses `SMAppService.mainApp`, which only works from the installed bundle, not `swift run`.
