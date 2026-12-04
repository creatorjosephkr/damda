import Foundation
import Testing
@testable import WinUSBCore

@Suite("FileCopier Tests")
struct FileCopierTests {
    @Test("Recursively copies files while excluding oversized install.wim case-insensitively")
    func copyExcludingWIM() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("winusb-copytest-\(UUID().uuidString)", isDirectory: true)
        let src = root.appendingPathComponent("src", isDirectory: true)
        let dst = root.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: src.appendingPathComponent("EFI/BOOT"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: src.appendingPathComponent("SOURCES"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let bootData = Data("UEFI_BOOTLOADER_BYTES".utf8)
        let setupData = Data("SETUP_EXE_BYTES".utf8)
        let wimData = Data(repeating: 0x77, count: 4096)

        try bootData.write(to: src.appendingPathComponent("EFI/BOOT/BOOTX64.EFI"))
        try setupData.write(to: src.appendingPathComponent("SOURCES/SETUP.EXE"))
        try wimData.write(to: src.appendingPathComponent("SOURCES/INSTALL.WIM"))

        try await FileCopier.copyDirectory(
            from: src,
            to: dst,
            excludingRelativePath: "sources/install.wim"
        ) { _, _, _ in }

        #expect(try Data(contentsOf: dst.appendingPathComponent("EFI/BOOT/BOOTX64.EFI")) == bootData)
        #expect(try Data(contentsOf: dst.appendingPathComponent("SOURCES/SETUP.EXE")) == setupData)
        #expect(!FileManager.default.fileExists(atPath: dst.appendingPathComponent("SOURCES/INSTALL.WIM").path))
    }
}
