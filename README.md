# Assemble

Menu bar app that moves every window of an app you pick (iTerm, Chrome, anything, or whichever app is in front)
to the monitor you pick and tiles them in an equal grid.

- **Left-click** the icon to assemble.
- **Right-click** to choose the app, the target monitor, gap size, and Open at Login.

Updates: Assemble checks GitHub Releases daily and offers to install new versions (or use
**Check for Updates…** in the menu). It installs only notarised builds signed by the same developer.

Build and install: `make run` (needs Xcode command line tools). The first click asks for Accessibility
permission (System Settings > Privacy & Security > Accessibility), which is what lets it move other apps' windows.

MIT License - Copyright (c) fintonlabs.com
