import Foundation
import Testing
@testable import WinUSBCore

@Suite("DiskManagementModels Tests")
struct DiskManagementTests {
    @Test("Sanitizes and validates volume labels across ExFAT, FAT32, APFS, and JHFS+")
    func fileSystemLabels() {
        // ExFAT: max 11 chars, disallows \/:*?"<>|
        #expect(DiskFileSystem.exfat.sanitizeLabel("My:Drive*Test123") == "MyDriveTest")
        #expect(DiskFileSystem.exfat.validateLabel("DAMDA_USB") == nil)
        #expect(DiskFileSystem.exfat.validateLabel("TOO_LONG_EXFAT") != nil)
        #expect(DiskFileSystem.exfat.validateLabel("BAD:NAME") != nil)
        #expect(DiskFileSystem.exfat.validateLabel("   ") != nil)

        // FAT32: uppercase ASCII A-Z, 0-9, -, _, max 11
        #expect(DiskFileSystem.fat32.sanitizeLabel("damda-usb") == "DAMDA-USB")
        #expect(DiskFileSystem.fat32.validateLabel("damda") != nil)
        #expect(DiskFileSystem.fat32.validateLabel("DAMDA_USB") == nil)

        // APFS & JHFS+: up to 63 chars, disallows / and :
        #expect(DiskFileSystem.apfs.sanitizeLabel("담다:백업/USB") == "담다백업USB")
        #expect(DiskFileSystem.apfs.validateLabel("담다 백업 드라이브") == nil)
        #expect(DiskFileSystem.jhfsPlus.validateLabel("Mac/USB") != nil)
        #expect(DiskFileSystem.jhfsPlus.validateLabel("Mac USB") == nil)
    }

    @Test("Validates multi-partition specifications and APFS GPT constraint")
    func validatePartitionSpecs() {
        let validTwo = [
            PartitionSpec(name: "DATA", fileSystem: .exfat, sizePercent: 60),
            PartitionSpec(name: "MAC", fileSystem: .apfs, sizePercent: 40)
        ]
        #expect(PartitionSpec.validate(validTwo, scheme: .gpt) == nil)
        #expect(PartitionSpec.validate(validTwo, scheme: .mbr) != nil)

        let wrongSum = [
            PartitionSpec(name: "DATA", fileSystem: .exfat, sizePercent: 50),
            PartitionSpec(name: "BACKUP", fileSystem: .exfat, sizePercent: 40)
        ]
        #expect(PartitionSpec.validate(wrongSum, scheme: .gpt) != nil)

        let tooMany = (1...5).map {
            PartitionSpec(name: "P\($0)", fileSystem: .exfat, sizePercent: 20)
        }
        #expect(PartitionSpec.validate(tooMany, scheme: .gpt) != nil)

        let emptyLabel = [
            PartitionSpec(name: "", fileSystem: .exfat, sizePercent: 100)
        ]
        #expect(PartitionSpec.validate(emptyLabel, scheme: .gpt) != nil)
    }

    @Test("Builds exact diskutil partitionDisk CLI arguments with fit-to-fill final partition")
    func buildPartitionArgs() {
        let specs = [
            PartitionSpec(name: "WIN", fileSystem: .fat32, sizePercent: 30),
            PartitionSpec(name: "DATA", fileSystem: .exfat, sizePercent: 50),
            PartitionSpec(name: "MAC", fileSystem: .apfs, sizePercent: 20)
        ]

        let args = PartitionSpec.buildDiskutilArguments(
            bsdName: "disk4",
            scheme: .gpt,
            specs: specs
        )

        #expect(args == [
            "partitionDisk",
            "/dev/disk4",
            "3",
            "GPT",
            "FAT32", "WIN", "30%",
            "ExFAT", "DATA", "50%",
            "APFS", "MAC", "0"
        ])
    }
}
