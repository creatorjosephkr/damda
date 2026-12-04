import Foundation
import os

/// Splits oversized `install.wim` files into FAT32-compatible `.swm` parts using `wimlib-imagex`.
public enum WimSplitter {
    /// Parses a progress fraction (0.0...1.0) from a single `wimlib-imagex split` output line.
    public static func parseProgressFraction(from line: String) -> Double? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Example: "Splitting WIM: 45 MiB of 100 MiB (45%) written, part 1 of 2"
        if let mibRange = trimmed.range(
            of: #"(\d+)\s*MiB\s+of\s+(\d+)\s*MiB"#,
            options: .regularExpression
        ) {
            let sub = String(trimmed[mibRange])
            let numbers = sub.matches(of: /\d+/).compactMap { Double($0.output) }
            if numbers.count >= 2, numbers[1] > 0 {
                return min(max(numbers[0] / numbers[1], 0), 1)
            }
        }

        // Example: "(45%)" or "45%"
        if let pctRange = trimmed.range(of: #"(\d{1,3})\s*%"#, options: .regularExpression) {
            let sub = String(trimmed[pctRange])
            if let numMatch = sub.firstMatch(of: /\d+/), let pct = Double(numMatch.output) {
                return min(max(pct / 100.0, 0), 1)
            }
        }

        return nil
    }

    public static func splitWIM(
        wimlibURL: URL,
        sourceWIM: URL,
        destinationSWM: URL,
        splitSizeMB: Int = CreationOptions.defaultWimSplitSizeMB,
        onProgress: @Sendable @escaping (Double, String) -> Void
    ) async throws {
        let destParent = destinationSWM.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: destParent, withIntermediateDirectories: true)

        final class LineBuffer: @unchecked Sendable {
            let lock = OSAllocatedUnfairLock()
            var buffer = ""
            var lastFraction: Double = 0
        }

        let lineBuffer = LineBuffer()

        let result = try await CommandRunner.run(
            executableURL: wimlibURL,
            arguments: [
                "split",
                sourceWIM.path,
                destinationSWM.path,
                String(splitSizeMB)
            ],
            onStdoutChunk: { data in
                guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return }
                let completedLines: [String] = lineBuffer.lock.withLock {
                    lineBuffer.buffer.append(text)
                    var lines: [String] = []
                    while let idx = lineBuffer.buffer.firstIndex(where: { $0 == "\r" || $0 == "\n" }) {
                        let line = String(lineBuffer.buffer[..<idx])
                        let nextIdx = lineBuffer.buffer.index(after: idx)
                        lineBuffer.buffer = String(lineBuffer.buffer[nextIdx...])
                        let cleaned = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty {
                            lines.append(cleaned)
                        }
                    }
                    return lines
                }

                for line in completedLines {
                    if let fraction = parseProgressFraction(from: line) {
                        let shouldEmit = lineBuffer.lock.withLock {
                            if fraction >= lineBuffer.lastFraction {
                                lineBuffer.lastFraction = fraction
                                return true
                            }
                            return false
                        }
                        if shouldEmit {
                            onProgress(fraction, line)
                        }
                    }
                }
            }
        )

        // Flush any remaining partial line
        let trailingLine = lineBuffer.lock.withLock {
            lineBuffer.buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !trailingLine.isEmpty, let fraction = parseProgressFraction(from: trailingLine) {
            onProgress(fraction, trailingLine)
        }

        guard result.exitCode == 0 else {
            throw WinUSBError.wimlibFailed(
                exitCode: result.exitCode,
                stderr: result.stderrString.isEmpty ? result.stdoutString : result.stderrString
            )
        }

        onProgress(1.0, "install.wim 분할 완료")
    }
}
