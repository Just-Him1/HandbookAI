import Foundation

/// Finds a Claude Code program on this Mac and checks that it's signed in.
public struct ClaudeInstall: Equatable, Sendable {
    public let path: String
    public let version: String

    public enum Status: Equatable, Sendable {
        case ready(ClaudeInstall)
        case notSignedIn(ClaudeInstall)
        case notInstalled
    }

    /// --restricted, which locks Claude to one folder, arrived in this version.
    static let minimumVersion = "2.1.248"

    /// Standalone installs first, then the Claude desktop app's copy.
    static func candidates(home: String = NSHomeDirectory()) -> [String] {
        var paths = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]

        // The desktop app keeps each version at claude-code/<version>/<build>/claude.app.
        let base = "\(home)/Library/Application Support/Claude/claude-code"
        let files = FileManager.default
        let versions = ((try? files.contentsOfDirectory(atPath: base)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        for version in versions {
            let inside = "claude.app/Contents/MacOS/claude"
            paths.append("\(base)/\(version)/\(inside)")
            for build in (try? files.contentsOfDirectory(atPath: "\(base)/\(version)")) ?? [] {
                paths.append("\(base)/\(version)/\(build)/\(inside)")
            }
        }
        return paths.filter { files.isExecutableFile(atPath: $0) }
    }

    /// Blocking; call it off the main thread.
    public static func check() -> Status {
        var signedOut: ClaudeInstall?
        for path in candidates() {
            guard let output = run(path, ["--version"])?.output,
                  let version = output.split(separator: " ").first.map(String.init),
                  version.compare(minimumVersion, options: .numeric) != .orderedAscending else { continue }
            let install = ClaudeInstall(path: path, version: version)
            if run(path, ["auth", "status"])?.code == 0 { return .ready(install) }
            signedOut = signedOut ?? install
        }
        return signedOut.map(Status.notSignedIn) ?? .notInstalled
    }

    /// A small, fixed environment. API keys are left out on purpose so the
    /// subscription sign-in is always what gets used.
    static var environment: [String: String] {
        let current = ProcessInfo.processInfo.environment
        var env = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(),
                   "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]
        env["TMPDIR"] = current["TMPDIR"]
        // Testing only: an address nothing answers at, which is what being offline looks like.
        if DocumentStore.testHome != nil, current["HANDBOOKAI_OFFLINE"] != nil { env["ANTHROPIC_BASE_URL"] = "http://127.0.0.1:9" }
        return env
    }

    private static func run(_ path: String, _ arguments: [String]) -> (code: Int32, output: String)? {
        let process = Process()
        let out = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if process.isRunning { process.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
