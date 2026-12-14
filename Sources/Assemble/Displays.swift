// MIT License - Copyright (c) fintonlabs.com
import AppKit

/// A connected monitor, identified by its display UUID, which survives
/// replugging and reordering (screen indexes and display IDs do not).
struct Display {
    let uuid: String
    let name: String
    let screen: NSScreen

    var sizeLabel: String {
        "\(Int(screen.frame.width)) × \(Int(screen.frame.height))"
    }

    /// The usable area (minus menu bar and Dock) in top-left-origin global
    /// coordinates, which is what AppleScript `bounds` expects.
    var usableRectTopLeft: CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let v = screen.visibleFrame
        return CGRect(x: v.minX, y: primaryHeight - v.maxY, width: v.width, height: v.height)
    }

    static func all() -> [Display] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let cfUUID = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
                  let uuid = CFUUIDCreateString(nil, cfUUID) as String?
            else { return nil }
            return Display(uuid: uuid, name: screen.localizedName, screen: screen)
        }
    }

    static func find(uuid: String) -> Display? {
        all().first { $0.uuid == uuid }
    }
}
