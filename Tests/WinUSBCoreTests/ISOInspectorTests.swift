import Foundation
import Testing
@testable import WinUSBCore

@Suite("ISOInspector Tests")
struct ISOInspectorTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("winusb-isotest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Validates case-insensitive x64 ISO directory with SOURCES/INSTALL.WIM")
    func validX64UppercaseLayout() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let efiDir = root.appendingPathComponent("EFI/BOOT", isDirectory: true)
        let sourcesDir = root.appendingPathComponent("SOURCES", isDirectory: true)
        try FileManager.default.createDirectory(at: efiDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sourcesDir, withIntermediateDirectories: true)

        try Data(repeating: 0xAA, count: 1024).write(to: efiDir.appendingPathComponent("BOOTX64.EFI"))
        try Data(repeating: 0xBB, count: 4096).write(to: sourcesDir.appendingPathComponent("INSTALL.WIM"))

        let info = try await ISOInspector.inspectMountedDirectory(
            rootURL: root,
            isoURL: URL(fileURLWithPath: "/tmp/Win11_24H2_Korean_x64.iso"),
            isoFileSize: 5120,
            wimlibURL: nil
        )

        #expect(info.architecture == .x64)
        #expect(info.installImageRelativePath == "SOURCES/INSTALL.WIM")
        #expect(info.isWIM == true)
        #expect(info.needsWIMSplit == false)
        #expect(info.totalContentSize == 5120)
        #expect(info.summaryTitle == "Windows 11 (x64)")
    }

    @Test("Validates ARM64 ISO directory with sources/install.esd")
    func validARM64ESDLayout() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let efiDir = root.appendingPathComponent("efi/boot", isDirectory: true)
        let sourcesDir = root.appendingPathComponent("sources", isDirectory: true)
        try FileManager.default.createDirectory(at: efiDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sourcesDir, withIntermediateDirectories: true)

        try Data(repeating: 0x11, count: 512).write(to: efiDir.appendingPathComponent("bootaa64.efi"))
        try Data(repeating: 0x22, count: 2048).write(to: sourcesDir.appendingPathComponent("install.esd"))

        let info = try await ISOInspector.inspectMountedDirectory(
            rootURL: root,
            isoURL: URL(fileURLWithPath: "/tmp/Win11_ARM64.iso"),
            isoFileSize: 2560,
            wimlibURL: nil
        )

        #expect(info.architecture == .arm64)
        #expect(info.installImageRelativePath == "sources/install.esd")
        #expect(info.isWIM == false)
        #expect(info.needsWIMSplit == false)
    }

    @Test("Rejects ISO missing UEFI bootloader")
    func missingBootloader() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let sourcesDir = root.appendingPathComponent("sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sourcesDir, withIntermediateDirectories: true)
        try Data(repeating: 0x01, count: 100).write(to: sourcesDir.appendingPathComponent("install.wim"))

        await #expect(throws: WinUSBError.self) {
            _ = try await ISOInspector.inspectMountedDirectory(
                rootURL: root,
                isoURL: URL(fileURLWithPath: "/tmp/invalid.iso"),
                isoFileSize: 100,
                wimlibURL: nil
            )
        }
    }

    @Test("Rejects ISO missing install.wim and install.esd")
    func missingInstallImage() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let efiDir = root.appendingPathComponent("efi/boot", isDirectory: true)
        try FileManager.default.createDirectory(at: efiDir, withIntermediateDirectories: true)
        try Data(repeating: 0x01, count: 100).write(to: efiDir.appendingPathComponent("bootx64.efi"))

        await #expect(throws: WinUSBError.self) {
            _ = try await ISOInspector.inspectMountedDirectory(
                rootURL: root,
                isoURL: URL(fileURLWithPath: "/tmp/invalid.iso"),
                isoFileSize: 100,
                wimlibURL: nil
            )
        }
    }

    @Test("Parses wimlib-imagex info edition output")
    func parseWimInfo() {
        let sampleOutput = """
        WIM Information:
        ----------------
        Path:           install.wim
        Image Count:    2

        Available Images:
        -----------------
        Index:                  1
        Name:                   Windows 11 Home
        Description:            Windows 11 Home
        Display Name:           Windows 11 Home
        Architecture:           x86_64

        Index:                  2
        Name:                   Windows 11 Pro
        Description:            Windows 11 Pro
        Display Name:           Windows 11 Pro
        Architecture:           x86_64
        """

        let editions = ISOInspector.parseWimInfoOutput(sampleOutput)
        #expect(editions.count == 2)
        #expect(editions[0].id == 1)
        #expect(editions[0].name == "Windows 11 Home")
        #expect(editions[1].id == 2)
        #expect(editions[1].name == "Windows 11 Pro")
        #expect(editions[1].architecture == "x86_64")
    }
}
