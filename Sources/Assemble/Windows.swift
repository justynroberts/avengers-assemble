// MIT License - Copyright (c) fintonlabs.com
import AppKit
import ApplicationServices

/// Moves any app's windows through the Accessibility API. Needs the
/// Accessibility permission (System Settings > Privacy & Security >
/// Accessibility > Assemble). Coordinates are top-left-origin global points.
enum Windows {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that leads to the Accessibility setting.
    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// The app's normal windows on the current Space, front to back. Skips
    /// minimised and full-screen windows, dialogs, panels and palettes.
    static func tileable(of app: NSRunningApplication) -> [AXUIElement] {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        guard let windows = attribute(axApp, kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        return windows.filter { w in
            attribute(w, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
                && attribute(w, kAXMinimizedAttribute) as? Bool != true
                && attribute(w, "AXFullScreen") as? Bool != true
        }
    }

    /// Size, then position, then size again: the first resize can be clamped
    /// by the screen the window is leaving.
    static func place(_ window: AXUIElement, in frame: CGRect) {
        var size = frame.size
        var origin = frame.origin
        guard let s = AXValueCreate(.cgSize, &size), let p = AXValueCreate(.cgPoint, &origin) else { return }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
    }

    /// Chrome, Electron apps and others turn on AXEnhancedUserInterface when an
    /// accessibility client is present, which animates and drops AX moves.
    /// Switch it off for the duration and put it back afterwards.
    static func withEnhancedUIOff(_ app: NSRunningApplication, _ body: () -> Void) {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        let key = "AXEnhancedUserInterface" as CFString
        let wasOn = attribute(axApp, key as String) as? Bool == true
        if wasOn { AXUIElementSetAttributeValue(axApp, key, kCFBooleanFalse) }
        body()
        if wasOn { AXUIElementSetAttributeValue(axApp, key, kCFBooleanTrue) }
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
