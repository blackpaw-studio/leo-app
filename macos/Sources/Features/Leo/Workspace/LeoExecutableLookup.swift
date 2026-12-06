import Foundation

/// Finds `git` and `rg` for the local runner, in Swift, before anything is launched: a missing
/// tool becomes `.toolMissing` with no process and no shell.
///
/// Order: the Homebrew prefixes first, then the inherited `PATH`. The one exception is
/// `/usr/bin/git`: on a Mac without the Command Line Tools it is a shim that pops the system
/// install dialog when launched, which would appear in the middle of a status poll. So it is
/// accepted only when `xcode-select -p` succeeds (asked once per launch).
struct LeoExecutableLookup: Sendable {
    static let homebrewDirectories = ["/opt/homebrew/bin", "/usr/local/bin"]
    static let developerToolShims: Set<String> = ["/usr/bin/git"]

    var isExecutable: @Sendable (String) -> Bool
    /// The inherited `PATH`.
    var path: String
    var hasCommandLineTools: @Sendable () -> Bool

    init(
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        path: String = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin",
        hasCommandLineTools: @escaping @Sendable () -> Bool = { LeoCommandLineTools.isInstalled }
    ) {
        self.isExecutable = isExecutable
        self.path = path
        self.hasCommandLineTools = hasCommandLineTools
    }

    /// The directories searched, in order, without duplicates and without relative entries.
    var searchDirectories: [String] {
        var seen = Set<String>()
        return (Self.homebrewDirectories + path.split(separator: ":").map(String.init))
            .filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    /// `PATH` for a launched tool: the inherited one extended with the Homebrew prefixes.
    var launchPath: String { searchDirectories.joined(separator: ":") }

    func resolve(_ tool: String) -> URL? {
        guard !tool.isEmpty, !tool.contains("/") else { return nil }
        for directory in searchDirectories {
            let candidate = "\(directory)/\(tool)"
            guard isExecutable(candidate) else { continue }
            if Self.developerToolShims.contains(candidate), !hasCommandLineTools() { continue }
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }
}

enum LeoCommandLineTools {
    /// Whether `xcode-select -p` succeeds, asked once per launch.
    static let isInstalled: Bool = {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }()
}
