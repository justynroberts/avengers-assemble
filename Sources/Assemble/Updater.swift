// MIT License - Copyright (c) fintonlabs.com
import AppKit
import Security

/// Self-update from GitHub Releases. Checks `releases/latest`, downloads the
/// .dmg, and installs the app inside it only if it is signed with a Developer
/// ID from the same team as the running copy and Gatekeeper accepts it as
/// notarised. The repo must be public: the API returns 404 for private ones.
struct Release {
    let version: String
    let dmgURL: URL
    let pageURL: URL
}

enum UpdateError: LocalizedError {
    case unreachable(String)
    case noDiskImage
    case notInstallable(String)
    case untrusted(String)

    var errorDescription: String? {
        switch self {
        case .unreachable(let why): return "Couldn't reach GitHub releases (\(why))."
        case .noDiskImage: return "The latest release has no disk image attached."
        case .notInstallable(let why): return why
        case .untrusted(let why): return "The downloaded app failed its signature check: \(why)"
        }
    }
}

enum Updater {
    static let bundleID = Bundle.main.bundleIdentifier ?? "com.fintonlabs.assemble"
    static var repo: String { Bundle.main.infoDictionary?["AssembleUpdateRepo"] as? String ?? "" }
    static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0" }

    // MARK: Checking

    static func latest() async throws -> Release {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw UpdateError.unreachable("no repository configured")
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw UpdateError.unreachable(status == 404 ? "no public release found" : "HTTP \(status)")
        }
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Payload: Decodable { let tag_name: String; let html_url: URL; let assets: [Asset] }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard let dmg = payload.assets.first(where: { $0.name.hasSuffix(".dmg") }) else { throw UpdateError.noDiskImage }
        let version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        return Release(version: version, dmgURL: dmg.browser_download_url, pageURL: payload.html_url)
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Installing

    /// Downloads, verifies and swaps in the new app. Returns the installed
    /// path; the caller relaunches.
    static func install(_ release: Release) async throws -> URL {
        let current = Bundle.main.bundleURL
        let parent = current.deletingLastPathComponent()
        guard current.pathExtension == "app" else {
            throw UpdateError.notInstallable("Assemble isn't running from an app bundle.")
        }
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw UpdateError.notInstallable("Can't write to \(parent.path). Download the update manually.")
        }
        guard let ownTeam = teamIdentifier(ofRunning: ()) else {
            throw UpdateError.notInstallable("This copy isn't signed with a team ID, so updates can't be verified.")
        }

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("assemble-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let (downloaded, response) = try await URLSession.shared.download(from: release.dmgURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unreachable("download failed") }
        let dmg = work.appendingPathComponent("update.dmg")
        try FileManager.default.moveItem(at: downloaded, to: dmg)

        let mount = work.appendingPathComponent("mnt")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }

        let newApp = mount.appendingPathComponent(current.lastPathComponent)
        guard FileManager.default.fileExists(atPath: newApp.path) else {
            throw UpdateError.notInstallable("The disk image doesn't contain \(current.lastPathComponent).")
        }
        try verify(newApp, team: ownTeam)

        // Stage beside the current app (same volume), then swap atomically.
        let staged = parent.appendingPathComponent(".\(current.deletingPathExtension().lastPathComponent)-update.app")
        try? FileManager.default.removeItem(at: staged)
        try run("/usr/bin/ditto", [newApp.path, staged.path])
        _ = try FileManager.default.replaceItemAt(current, withItemAt: staged)
        return current
    }

    /// Developer ID from our team, our bundle ID, valid seal, and Gatekeeper
    /// accepts it (which requires notarisation).
    private static func verify(_ app: URL, team: String) throws {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &staticCode) == errSecSuccess, let code = staticCode else {
            throw UpdateError.untrusted("unreadable signature")
        }
        let requirementText = """
        identifier "\(bundleID)" and anchor apple generic \
        and certificate 1[field.1.2.840.113635.100.6.2.6] \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] \
        and certificate leaf[subject.OU] = "\(team)"
        """
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess else {
            throw UpdateError.untrusted("bad requirement")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        let status = SecStaticCodeCheckValidity(code, flags, requirement)
        guard status == errSecSuccess else {
            throw UpdateError.untrusted("not signed by team \(team) (OSStatus \(status))")
        }
        do {
            try run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path])
        } catch {
            throw UpdateError.untrusted("Gatekeeper rejected it")
        }
    }

    private static func teamIdentifier(ofRunning _: Void) -> String? {
        var selfCode: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let selfCode,
              SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// Opens the new copy a moment after this one quits.
    static func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", app.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    @discardableResult
    private static func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        guard p.terminationStatus == 0 else {
            throw UpdateError.notInstallable("\(URL(fileURLWithPath: tool).lastPathComponent) failed: \(text.prefix(200))")
        }
        return text
    }
}
