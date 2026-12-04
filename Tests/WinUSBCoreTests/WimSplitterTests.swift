import Foundation
import Testing
@testable import WinUSBCore

@Suite("WimSplitter & Real wimlib Integration Tests")
struct WimSplitterTests {
    @Test("Parses progress fractions from wimlib-imagex split output lines")
    func parseProgress() {
        #expect(WimSplitter.parseProgressFraction(from: "Splitting WIM: 45 MiB of 100 MiB (45%) written, part 1 of 2") == 0.45)
        #expect(WimSplitter.parseProgressFraction(from: "Splitting WIM: 3800 MiB of 5000 MiB (76%) written, part 2 of 2") == 0.76)
        #expect(WimSplitter.parseProgressFraction(from: "100%") == 1.0)
        #expect(WimSplitter.parseProgressFraction(from: "Scanning WIM...") == nil)
    }

    @Test("Captures, inspects, and splits a temporary WIM file using wimlib-imagex")
    func realWimCaptureInfoAndSplit() async throws {
        guard let wimlibURL = WimlibLocator.locate() else {
            return
        }

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("winusb-wimtest-\(UUID().uuidString)", isDirectory: true)
        let srcDir = workDir.appendingPathComponent("src", isDirectory: true)
        let outDir = workDir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workDir) }

        // Create >2 MiB of pseudo-random incompressible data so splitting into 1 MiB parts yields multiple .swm files.
        var rng = SystemRandomNumberGenerator()
        var randomBytes = [UInt8](repeating: 0, count: 2_400_000)
        for idx in randomBytes.indices {
            randomBytes[idx] = UInt8.random(in: 0...255, using: &rng)
        }
        try Data(randomBytes).write(to: srcDir.appendingPathComponent("payload.bin"))

        let wimURL = workDir.appendingPathComponent("install.wim")
        let captureResult = try await CommandRunner.run(
            executableURL: wimlibURL,
            arguments: ["capture", srcDir.path, wimURL.path, "Windows 11 Pro", "--compress=none"]
        )
        #expect(captureResult.exitCode == 0)

        let infoResult = try await CommandRunner.run(
            executableURL: wimlibURL,
            arguments: ["info", wimURL.path]
        )
        #expect(infoResult.exitCode == 0)
        let editions = ISOInspector.parseWimInfoOutput(infoResult.stdoutString)
        #expect(editions.count == 1)
        #expect(editions[0].name == "Windows 11 Pro")

        let destSWM = outDir.appendingPathComponent("install.swm")
        try await WimSplitter.splitWIM(
            wimlibURL: wimlibURL,
            sourceWIM: wimURL,
            destinationSWM: destSWM,
            splitSizeMB: 1
        ) { _, _ in }

        #expect(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("install.swm").path))
        #expect(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("install2.swm").path))
    }
}
