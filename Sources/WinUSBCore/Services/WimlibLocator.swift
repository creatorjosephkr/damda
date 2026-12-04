import Foundation

/// Locates the `wimlib-imagex` helper binary inside the app bundle or on the host system.
public enum WimlibLocator {
    public static func locate(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        // 1. Standard .app bundle Contents/Helpers/wimlib-imagex
        candidates.append(
            bundle.bundleURL
                .appendingPathComponent("Contents", isDirectory: true)
                .appendingPathComponent("Helpers", isDirectory: true)
                .appendingPathComponent("wimlib-imagex")
        )

        // 2. Adjacent Helpers/wimlib-imagex next to executable
        if let executableDir = bundle.executableURL?.deletingLastPathComponent() {
            candidates.append(
                executableDir
                    .appendingPathComponent("Helpers", isDirectory: true)
                    .appendingPathComponent("wimlib-imagex")
            )
        }

        // 3. Standard Homebrew locations (Apple Silicon & Intel)
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/wimlib-imagex"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/wimlib-imagex"))

        // 4. PATH entries
        if let pathEnv = environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append(
                    URL(fileURLWithPath: String(dir), isDirectory: true)
                        .appendingPathComponent("wimlib-imagex")
                )
            }
        }

        for candidate in candidates {
            let path = candidate.path
            if fm.fileExists(atPath: path), fm.isExecutableFile(atPath: path) {
                return candidate
            }
        }
        return nil
    }

    public static func versionString(at wimlibURL: URL) async -> String? {
        do {
            let result = try await CommandRunner.run(
                executableURL: wimlibURL,
                arguments: ["--version"]
            )
            guard result.exitCode == 0 else { return nil }
            let firstLine = result.stdoutString
                .split(whereSeparator: \.isNewline)
                .first
                .map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return firstLine
        } catch {
            return nil
        }
    }
}
