// MIT License - Copyright (c) fintonlabs.com
import AppKit

/// Talks to iTerm2 over AppleScript. Needs the Automation permission
/// (System Settings > Privacy & Security > Automation > Assemble > iTerm).
enum ITerm {
    static let bundleID = "com.googlecode.iterm2"

    enum Failure: Error {
        case notAuthorised
        case script(String)
    }

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// IDs of iTerm windows that are on screen (minimised windows are skipped).
    static func visibleWindowIDs() throws -> [Int] {
        let source = """
        tell application id "\(bundleID)"
            set ids to {}
            repeat with w in windows
                set isMini to false
                try
                    set isMini to miniaturized of w
                end try
                if not isMini then set end of ids to (id of w)
            end repeat
            return ids
        end tell
        """
        let result = try run(source)
        guard result.numberOfItems > 0 else { return [] }
        return (1...result.numberOfItems).compactMap { result.atIndex($0)?.int32Value }.map(Int.init)
    }

    /// Moves each window to its frame (top-left-origin global coordinates).
    /// Bounds are set twice: moving between screens of different sizes can
    /// clamp the first attempt to the old screen.
    static func place(_ placements: [(id: Int, frame: CGRect)]) throws {
        guard !placements.isEmpty else { return }
        let lines = placements.map { p -> String in
            let f = p.frame
            let b = "{\(Int(f.minX)), \(Int(f.minY)), \(Int(f.maxX)), \(Int(f.maxY))}"
            return """
                    try
                        set bounds of window id \(p.id) to \(b)
                        set bounds of window id \(p.id) to \(b)
                    end try
            """
        }.joined(separator: "\n")
        _ = try run("tell application id \"\(bundleID)\"\n\(lines)\nend tell")
    }

    private static func run(_ source: String) throws -> NSAppleEventDescriptor {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { throw Failure.script("Could not compile script") }
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 { throw Failure.notAuthorised }
            throw Failure.script(error[NSAppleScript.errorMessage] as? String ?? "AppleScript error \(code)")
        }
        return result
    }
}
