import Foundation

/// Queries, validates, formats, and ejects external USB disks using `diskutil`.
public enum DiskManager {
    private static let diskutilURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
    private static let safetyMarginBytes: UInt64 = 128 * 1024 * 1024

    public static func defaultProtectedPaths() -> [String] {
        [
            Bundle.main.bundlePath,
            FileManager.default.currentDirectoryPath,
            NSHomeDirectory()
        ]
    }

    public static func listExternalDisks(
        includeNonRemovableExternal: Bool = false,
        protectedPaths: [String] = DiskManager.defaultProtectedPaths()
    ) async throws -> [DiskInfo] {
        let listResult = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: ["list", "-plist", "external"]
        )
        guard listResult.exitCode == 0 else {
            throw WinUSBError.commandFailed(
                command: "diskutil list -plist external",
                exitCode: listResult.exitCode,
                stderr: listResult.stderrString
            )
        }

        let decoder = PropertyListDecoder()
        let listPlist = try decoder.decode(DiskUtilListPlist.self, from: listResult.stdout)

        // Map APFS container volume mounts/names back to their physical whole disk BSD name (e.g. disk6s2 -> disk6).
        var apfsMountsByWholeDisk: [String: [String]] = [:]
        var apfsVolumeNamesByWholeDisk: [String: [String]] = [:]

        for entry in listPlist.allDisksAndPartitions {
            guard let stores = entry.apfsPhysicalStores,
                  let volumes = entry.apfsVolumes,
                  !stores.isEmpty, !volumes.isEmpty else {
                continue
            }
            let mounts = volumes.compactMap { $0.mountPoint }.filter { !$0.isEmpty }
            let names = volumes.compactMap { $0.volumeName }.filter { !$0.isEmpty }
            for store in stores {
                let wholeDisk = wholeDiskBSDName(fromPartitionBSD: store.deviceIdentifier)
                apfsMountsByWholeDisk[wholeDisk, default: []].append(contentsOf: mounts)
                apfsVolumeNamesByWholeDisk[wholeDisk, default: []].append(contentsOf: names)
            }
        }

        // Only inspect physical entries (entries that are not synthesized APFS containers without Partitions,
        // and we'll verify `VirtualOrPhysical == Physical` & `WholeDisk == true` via `diskutil info`).
        // Run `diskutil info` concurrently so one busy USB does not stall detection of newly plugged disks.
        let physicalEntries = listPlist.allDisksAndPartitions.filter { $0.apfsPhysicalStores == nil }
        let disks: [DiskInfo] = await withTaskGroup(of: DiskInfo?.self) { group in
            for entry in physicalEntries {
                let bsd = entry.deviceIdentifier
                let partitions = entry.partitions ?? []
                let content = entry.content
                let extraMounts = apfsMountsByWholeDisk[bsd] ?? []
                let extraNames = apfsVolumeNamesByWholeDisk[bsd] ?? []
                group.addTask {
                    guard let infoResult = try? await CommandRunner.run(
                        executableURL: diskutilURL,
                        arguments: ["info", "-plist", "/dev/\(bsd)"]
                    ),
                    infoResult.exitCode == 0,
                    let infoPlist = try? decoder.decode(DiskUtilInfoPlist.self, from: infoResult.stdout) else {
                        return nil
                    }
                    return infoPlist.toDiskInfo(
                        partitions: partitions,
                        partitionMapType: content,
                        extraMountPoints: extraMounts,
                        extraVolumeNames: extraNames,
                        usbLocationID: USBPortLocator.locationID(forBSDName: bsd)
                    )
                }
            }
            var collected: [DiskInfo] = []
            for await disk in group {
                if let disk {
                    collected.append(disk)
                }
            }
            return collected.sorted { $0.bsdName < $1.bsdName }
        }

        return DiskInfo.filterSelectable(
            disks,
            includeNonRemovableExternal: includeNonRemovableExternal,
            protectedPaths: protectedPaths
        )
    }

    /// Re-verifies all safety properties immediately before formatting a disk.
    public static func validateTargetDisk(
        bsdName: String,
        requiredBytes: UInt64,
        allowNonRemovableExternal: Bool,
        protectedPaths: [String] = DiskManager.defaultProtectedPaths()
    ) async throws -> DiskInfo {
        let infoResult = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: ["info", "-plist", "/dev/\(bsdName)"]
        )
        guard infoResult.exitCode == 0 else {
            throw WinUSBError.diskValidationFailed("디스크 정보를 가져올 수 없습니다 (\(bsdName)).")
        }

        let decoder = PropertyListDecoder()
        let infoPlist = try decoder.decode(DiskUtilInfoPlist.self, from: infoResult.stdout)

        // Also fetch partition + APFS container mounts across external disks so APFS mounts are checked accurately.
        let externalListResult = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: ["list", "-plist", "external"]
        )
        var partitions: [DiskUtilListPlist.PartitionEntry] = []
        var apfsMounts: [String] = []
        var apfsNames: [String] = []

        var partitionMapType: String?

        if externalListResult.exitCode == 0,
           let listPlist = try? decoder.decode(DiskUtilListPlist.self, from: externalListResult.stdout) {
            for entry in listPlist.allDisksAndPartitions {
                if entry.deviceIdentifier == bsdName {
                    partitions = entry.partitions ?? []
                    partitionMapType = entry.content
                }
                if let stores = entry.apfsPhysicalStores, let volumes = entry.apfsVolumes {
                    let matchesTarget = stores.contains {
                        wholeDiskBSDName(fromPartitionBSD: $0.deviceIdentifier) == bsdName
                    }
                    if matchesTarget {
                        apfsMounts.append(contentsOf: volumes.compactMap { $0.mountPoint })
                        apfsNames.append(contentsOf: volumes.compactMap { $0.volumeName })
                    }
                }
            }
        }

        let disk = infoPlist.toDiskInfo(
            partitions: partitions,
            partitionMapType: partitionMapType,
            extraMountPoints: apfsMounts,
            extraVolumeNames: apfsNames
        )

        guard !disk.isInternal else {
            throw WinUSBError.diskValidationFailed("내장 디스크(\(bsdName))는 안전을 위해 포맷할 수 없습니다.")
        }
        guard disk.isWholeDisk else {
            throw WinUSBError.diskValidationFailed("전체 디스크(\(bsdName))가 아닙니다.")
        }
        guard disk.isPhysical else {
            throw WinUSBError.diskValidationFailed("물리적 디스크(\(bsdName))가 아닙니다.")
        }
        guard !disk.isDiskImage else {
            throw WinUSBError.diskValidationFailed("디스크 이미지(\(bsdName))는 대상이 될 수 없습니다.")
        }
        if !allowNonRemovableExternal && !disk.isRemovableMedia {
            throw WinUSBError.diskValidationFailed("이동식 USB 미디어가 아닌 외장 디스크(\(bsdName))입니다.")
        }
        if disk.hasProtectedMountPoint(protectedPaths: protectedPaths) {
            throw WinUSBError.diskValidationFailed("시스템 또는 실행 중인 앱/작업 경로를 포함한 디스크(\(bsdName))는 보호됩니다.")
        }

        if requiredBytes > 0 {
            let requiredWithMargin = requiredBytes + safetyMarginBytes
            if disk.totalSize < requiredWithMargin {
                throw WinUSBError.insufficientDiskSpace(
                    required: requiredWithMargin,
                    available: disk.totalSize
                )
            }
        }

        return disk
    }

    /// Formats the target whole disk as FAT32 (`MS-DOS`) with GPT or MBR and returns the mounted partition URL.
    /// For GPT disks, removes any empty macOS-generated `EFI` System Partition (209 MB) so Windows Setup
    /// does not accidentally install its boot manager onto the USB drive instead of the target internal SSD.
    public static func formatDiskFAT32(
        bsdName: String,
        label: String,
        scheme: PartitionScheme
    ) async throws -> URL {
        if let validationError = CreationOptions.validateFAT32Label(label) {
            throw WinUSBError.diskFormatFailed(validationError)
        }

        let eraseArgs: [String]
        switch scheme {
        case .gpt:
            eraseArgs = ["partitionDisk", "/dev/\(bsdName)", "1", "GPT", "MS-DOS FAT32", label, "R"]
        case .mbr:
            eraseArgs = ["eraseDisk", "MS-DOS", label, "MBR", "/dev/\(bsdName)"]
        }

        let eraseResult = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: eraseArgs
        )

        guard eraseResult.exitCode == 0 else {
            let detail = eraseResult.stderrString.isEmpty ? eraseResult.stdoutString : eraseResult.stderrString
            throw WinUSBError.diskFormatFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let decoder = PropertyListDecoder()

        if scheme == .gpt {
            // If macOS still inserted a 209 MB EFI System Partition, remove it so the USB only has the FAT32 partition.
            if let listResult = try? await CommandRunner.run(
                executableURL: diskutilURL,
                arguments: ["list", "-plist", "/dev/\(bsdName)"]
            ),
            listResult.exitCode == 0,
            let plist = try? decoder.decode(DiskUtilListPlist.self, from: listResult.stdout) {
                for entry in plist.allDisksAndPartitions {
                    for part in entry.partitions ?? [] where part.content?.uppercased() == "EFI" {
                        _ = try? await CommandRunner.run(
                            executableURL: diskutilURL,
                            arguments: ["eraseVolume", "free", "free", "/dev/\(part.deviceIdentifier)"]
                        )
                    }
                }
            }
        }

        for attempt in 0..<20 {
            try Task.checkCancellation()
            let listResult = try await CommandRunner.run(
                executableURL: diskutilURL,
                arguments: ["list", "-plist", "/dev/\(bsdName)"]
            )
            if listResult.exitCode == 0,
               let plist = try? decoder.decode(DiskUtilListPlist.self, from: listResult.stdout) {
                for entry in plist.allDisksAndPartitions {
                    for part in entry.partitions ?? [] {
                        if let mp = part.mountPoint, !mp.isEmpty {
                            return URL(fileURLWithPath: mp, isDirectory: true)
                        }
                    }
                    // If the data partition was unmounted by removing the EFI partition, remount it.
                    if attempt == 2,
                       let dataPart = (entry.partitions ?? []).first(where: { $0.content?.uppercased() != "EFI" }) {
                        _ = try? await CommandRunner.run(
                            executableURL: diskutilURL,
                            arguments: ["mount", "/dev/\(dataPart.deviceIdentifier)"]
                        )
                    }
                }
            }
            try await Task.sleep(for: .milliseconds(250))
        }

        throw WinUSBError.mountPointNotFound(bsdName)
    }

    public static func ejectDisk(bsdName: String) async throws {
        let result = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: ["eject", "/dev/\(bsdName)"]
        )
        guard result.exitCode == 0 else {
            let detail = result.stderrString.isEmpty ? result.stdoutString : result.stderrString
            throw WinUSBError.commandFailed(
                command: "diskutil eject /dev/\(bsdName)",
                exitCode: result.exitCode,
                stderr: detail
            )
        }
    }

    // MARK: - USB Partition Management & Formatting

    /// Formats a whole external disk with a single partition in the chosen file system and partition map.
    @discardableResult
    public static func formatDisk(
        bsdName: String,
        fileSystem: DiskFileSystem,
        label: String,
        scheme: PartitionScheme,
        allowNonRemovableExternal: Bool
    ) async throws -> URL? {
        if let validationError = fileSystem.validateLabel(label) {
            throw WinUSBError.diskFormatFailed(validationError)
        }
        if fileSystem.requiresGPT && scheme != .gpt {
            throw WinUSBError.diskFormatFailed("APFS 파일시스템은 GPT 파티션 방식에서만 사용할 수 있습니다.")
        }

        _ = try await validateTargetDisk(
            bsdName: bsdName,
            requiredBytes: 0,
            allowNonRemovableExternal: allowNonRemovableExternal
        )

        let eraseResult = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: [
                "eraseDisk",
                fileSystem.diskutilArgument,
                label,
                scheme.diskutilArgument,
                "/dev/\(bsdName)"
            ]
        )

        guard eraseResult.exitCode == 0 else {
            let detail = eraseResult.stderrString.isEmpty ? eraseResult.stdoutString : eraseResult.stderrString
            throw WinUSBError.diskFormatFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let decoder = PropertyListDecoder()
        for _ in 0..<8 {
            try Task.checkCancellation()
            let listResult = try await CommandRunner.run(
                executableURL: diskutilURL,
                arguments: ["list", "-plist", "/dev/\(bsdName)"]
            )
            if listResult.exitCode == 0,
               let plist = try? decoder.decode(DiskUtilListPlist.self, from: listResult.stdout) {
                for entry in plist.allDisksAndPartitions {
                    for part in entry.partitions ?? [] {
                        if let mp = part.mountPoint, !mp.isEmpty {
                            return URL(fileURLWithPath: mp, isDirectory: true)
                        }
                    }
                }
            }
            try await Task.sleep(for: .milliseconds(250))
        }

        return nil
    }

    /// Deletes a single partition (turning it into free space) using `diskutil eraseVolume free free`.
    public static func deletePartition(
        partitionBSDName: String,
        allowNonRemovableExternal: Bool
    ) async throws {
        let wholeDiskBSD = wholeDiskBSDName(fromPartitionBSD: partitionBSDName)
        guard partitionBSDName != wholeDiskBSD else {
            throw WinUSBError.diskValidationFailed("유효한 파티션 식별자가 아닙니다 (\(partitionBSDName)).")
        }

        _ = try await validateTargetDisk(
            bsdName: wholeDiskBSD,
            requiredBytes: 0,
            allowNonRemovableExternal: allowNonRemovableExternal
        )

        let result = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: ["eraseVolume", "free", "free", "/dev/\(partitionBSDName)"]
        )

        guard result.exitCode == 0 else {
            let detail = result.stderrString.isEmpty ? result.stdoutString : result.stderrString
            throw WinUSBError.diskFormatFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Formats a single existing partition in place without altering the rest of the disk's partition table.
    public static func formatPartition(
        partitionBSDName: String,
        fileSystem: DiskFileSystem,
        label: String,
        allowNonRemovableExternal: Bool
    ) async throws {
        if let validationError = fileSystem.validateLabel(label) {
            throw WinUSBError.diskFormatFailed(validationError)
        }

        let wholeDiskBSD = wholeDiskBSDName(fromPartitionBSD: partitionBSDName)
        guard partitionBSDName != wholeDiskBSD else {
            throw WinUSBError.diskValidationFailed("유효한 파티션 식별자가 아닙니다 (\(partitionBSDName)).")
        }

        _ = try await validateTargetDisk(
            bsdName: wholeDiskBSD,
            requiredBytes: 0,
            allowNonRemovableExternal: allowNonRemovableExternal
        )

        let result = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: [
                "eraseVolume",
                fileSystem.diskutilArgument,
                label,
                "/dev/\(partitionBSDName)"
            ]
        )

        guard result.exitCode == 0 else {
            let detail = result.stderrString.isEmpty ? result.stdoutString : result.stderrString
            throw WinUSBError.diskFormatFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Repartitions an entire external disk into 1~4 partitions using `diskutil partitionDisk`.
    public static func repartitionDisk(
        bsdName: String,
        scheme: PartitionScheme,
        specs: [PartitionSpec],
        allowNonRemovableExternal: Bool
    ) async throws {
        if let validationError = PartitionSpec.validate(specs, scheme: scheme) {
            throw WinUSBError.diskFormatFailed(validationError)
        }

        _ = try await validateTargetDisk(
            bsdName: bsdName,
            requiredBytes: 0,
            allowNonRemovableExternal: allowNonRemovableExternal
        )

        let args = PartitionSpec.buildDiskutilArguments(
            bsdName: bsdName,
            scheme: scheme,
            specs: specs
        )

        let result = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: args
        )

        guard result.exitCode == 0 else {
            let detail = result.stderrString.isEmpty ? result.stdoutString : result.stderrString
            throw WinUSBError.diskFormatFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    public static func mountPartition(partitionBSDName: String) async throws {
        let result = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: ["mount", "/dev/\(partitionBSDName)"]
        )
        guard result.exitCode == 0 else {
            let detail = result.stderrString.isEmpty ? result.stdoutString : result.stderrString
            throw WinUSBError.commandFailed(
                command: "diskutil mount /dev/\(partitionBSDName)",
                exitCode: result.exitCode,
                stderr: detail
            )
        }
    }

    public static func unmountPartition(partitionBSDName: String) async throws {
        let result = try await CommandRunner.run(
            executableURL: diskutilURL,
            arguments: ["unmount", "/dev/\(partitionBSDName)"]
        )
        guard result.exitCode == 0 else {
            let detail = result.stderrString.isEmpty ? result.stdoutString : result.stderrString
            throw WinUSBError.commandFailed(
                command: "diskutil unmount /dev/\(partitionBSDName)",
                exitCode: result.exitCode,
                stderr: detail
            )
        }
    }

    /// Converts e.g. `disk6s2` -> `disk6`.
    static func wholeDiskBSDName(fromPartitionBSD bsd: String) -> String {
        if let range = bsd.range(of: #"^(disk\d+)"#, options: .regularExpression) {
            return String(bsd[range])
        }
        return bsd
    }
}
