import Foundation

/// Mounts and inspects Windows 10/11 ISO images without modifying them.
public enum ISOInspector {
    private static let hdiutilURL = URL(fileURLWithPath: "/usr/bin/hdiutil")

    public struct MountedISO: Sendable {
        public let mountPoint: URL
        public let devEntry: String?
        public let mountParentDir: URL
    }

    private struct HDIUtilAttachPlist: Decodable {
        let systemEntities: [Entity]

        enum CodingKeys: String, CodingKey {
            case systemEntities = "system-entities"
        }

        struct Entity: Decodable {
            let devEntry: String?
            let mountPoint: String?

            enum CodingKeys: String, CodingKey {
                case devEntry = "dev-entry"
                case mountPoint = "mount-point"
            }
        }
    }

    public static func mountISO(at isoURL: URL) async throws -> MountedISO {
        let fm = FileManager.default
        let mountParent = fm.temporaryDirectory.appendingPathComponent("winusb-iso-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: mountParent, withIntermediateDirectories: true)

        let result = try await CommandRunner.run(
            executableURL: hdiutilURL,
            arguments: [
                "attach",
                "-readonly",
                "-nobrowse",
                "-plist",
                "-mountrandom",
                mountParent.path,
                isoURL.path
            ]
        )

        guard result.exitCode == 0 else {
            try? fm.removeItem(at: mountParent)
            let detail = result.stderrString.isEmpty ? result.stdoutString : result.stderrString
            throw WinUSBError.isoMountFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let decoder = PropertyListDecoder()
        guard let plist = try? decoder.decode(HDIUtilAttachPlist.self, from: result.stdout),
              let entity = plist.systemEntities.first(where: { ($0.mountPoint ?? "").isEmpty == false }),
              let mountPath = entity.mountPoint else {
            try? fm.removeItem(at: mountParent)
            throw WinUSBError.isoMountFailed("마운트된 볼륨 경로를 확인할 수 없습니다.")
        }

        return MountedISO(
            mountPoint: URL(fileURLWithPath: mountPath, isDirectory: true),
            devEntry: entity.devEntry,
            mountParentDir: mountParent
        )
    }

    public static func detachISO(_ mounted: MountedISO) async {
        let target = mounted.devEntry ?? mounted.mountPoint.path
        let first = try? await CommandRunner.run(
            executableURL: hdiutilURL,
            arguments: ["detach", target]
        )
        if first?.exitCode != 0 {
            _ = try? await CommandRunner.run(
                executableURL: hdiutilURL,
                arguments: ["detach", "-force", target]
            )
        }
        try? FileManager.default.removeItem(at: mounted.mountParentDir)
    }

    public static func inspectISO(at isoURL: URL, wimlibURL: URL?) async throws -> WindowsISOInfo {
        let attrs = try FileManager.default.attributesOfItem(atPath: isoURL.path)
        let isoFileSize = (attrs[.size] as? NSNumber)?.uint64Value ?? 0

        let mounted = try await mountISO(at: isoURL)
        do {
            let info = try await inspectMountedDirectory(
                rootURL: mounted.mountPoint,
                isoURL: isoURL,
                isoFileSize: isoFileSize,
                wimlibURL: wimlibURL
            )
            await detachISO(mounted)
            return info
        } catch {
            await detachISO(mounted)
            throw error
        }
    }

    /// Inspects an already-mounted ISO directory (also directly testable with temporary fixture directories).
    public static func inspectMountedDirectory(
        rootURL: URL,
        isoURL: URL,
        isoFileSize: UInt64,
        wimlibURL: URL?
    ) async throws -> WindowsISOInfo {
        let fm = FileManager.default
        let standardizedRoot = rootURL.standardizedFileURL

        guard let enumerator = fm.enumerator(
            at: standardizedRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
            options: []
        ) else {
            throw WinUSBError.invalidISO("ISO 내부 파일 목록을 읽을 수 없습니다.")
        }

        let rootPrefix = standardizedRoot.path.hasSuffix("/")
            ? standardizedRoot.path
            : standardizedRoot.path + "/"

        var hasBootX64 = false
        var hasBootAA64 = false
        var installWIM: (url: URL, relativePath: String, size: UInt64)?
        var installESD: (url: URL, relativePath: String, size: UInt64)?
        var totalContentSize: UInt64 = 0
        var oversizedOtherFiles: [(name: String, size: UInt64)] = []

        while let fileURL = enumerator.nextObject() as? URL {
            try Task.checkCancellation()

            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else { continue }

            let fullPath = fileURL.standardizedFileURL.path
            let relPath = fullPath.hasPrefix(rootPrefix)
                ? String(fullPath.dropFirst(rootPrefix.count))
                : fileURL.lastPathComponent
            let lowerRel = relPath.lowercased()
            let fileSize = UInt64(max(values.fileSize ?? 0, 0))

            totalContentSize += fileSize

            if lowerRel == "efi/boot/bootx64.efi" {
                hasBootX64 = true
            } else if lowerRel == "efi/boot/bootaa64.efi" {
                hasBootAA64 = true
            } else if lowerRel == "sources/install.wim" {
                installWIM = (fileURL, relPath, fileSize)
            } else if lowerRel == "sources/install.esd" {
                installESD = (fileURL, relPath, fileSize)
            } else if fileSize > CreationOptions.fat32MaxFileSize {
                oversizedOtherFiles.append((relPath, fileSize))
            }
        }

        let architecture: WindowsArchitecture
        if hasBootX64 {
            architecture = .x64
        } else if hasBootAA64 {
            architecture = .arm64
        } else {
            throw WinUSBError.invalidISO("UEFI 부트로더(efi/boot/bootx64.efi 또는 bootaa64.efi)가 없습니다.")
        }

        let chosenInstall: (url: URL, relativePath: String, size: UInt64)
        let isWIM: Bool
        if let wim = installWIM {
            chosenInstall = wim
            isWIM = true
        } else if let esd = installESD {
            chosenInstall = esd
            isWIM = false
            if esd.size > CreationOptions.fat32MaxFileSize {
                throw WinUSBError.unsupportedOversizedFile(name: esd.relativePath, size: esd.size)
            }
        } else {
            throw WinUSBError.invalidISO("sources/install.wim 또는 sources/install.esd 파일을 찾을 수 없습니다.")
        }

        if let oversized = oversizedOtherFiles.first {
            throw WinUSBError.unsupportedOversizedFile(name: oversized.name, size: oversized.size)
        }

        var editions: [WindowsImageEdition] = []
        if let wimlibURL {
            if let result = try? await CommandRunner.run(
                executableURL: wimlibURL,
                arguments: ["info", chosenInstall.url.path]
            ), result.exitCode == 0 {
                editions = parseWimInfoOutput(result.stdoutString)
            }
        }

        let needsWIMSplit = isWIM && chosenInstall.size > CreationOptions.fat32MaxFileSize
        let summaryTitle = deriveSummaryTitle(
            editions: editions,
            architecture: architecture,
            fileName: isoURL.lastPathComponent
        )

        return WindowsISOInfo(
            isoURL: isoURL,
            fileName: isoURL.lastPathComponent,
            isoFileSize: isoFileSize,
            totalContentSize: totalContentSize,
            architecture: architecture,
            installImageRelativePath: chosenInstall.relativePath,
            installImageSize: chosenInstall.size,
            isWIM: isWIM,
            needsWIMSplit: needsWIMSplit,
            editions: editions,
            summaryTitle: summaryTitle
        )
    }

    /// Parses image index blocks from `wimlib-imagex info` stdout.
    public static func parseWimInfoOutput(_ output: String) -> [WindowsImageEdition] {
        var editions: [WindowsImageEdition] = []
        var currentIndex: Int?
        var currentName: String?
        var currentDisplayName: String?
        var currentArch: String?

        func flushCurrent() {
            guard let index = currentIndex else { return }
            let resolvedName = currentName ?? currentDisplayName ?? "Windows Image \(index)"
            editions.append(
                WindowsImageEdition(
                    id: index,
                    name: resolvedName,
                    displayName: currentDisplayName,
                    architecture: currentArch
                )
            )
            currentIndex = nil
            currentName = nil
            currentDisplayName = nil
            currentArch = nil
        }

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let colonIdx = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colonIdx]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)

            switch key {
            case "Index":
                flushCurrent()
                currentIndex = Int(value)
            case "Name":
                if currentIndex != nil {
                    currentName = value
                }
            case "Display Name":
                if currentIndex != nil {
                    currentDisplayName = value
                }
            case "Architecture":
                if currentIndex != nil {
                    currentArch = value
                }
            default:
                break
            }
        }
        flushCurrent()

        return editions
    }

    private static func deriveSummaryTitle(
        editions: [WindowsImageEdition],
        architecture: WindowsArchitecture,
        fileName: String
    ) -> String {
        let joined = editions.map { "\($0.name) \($0.displayName ?? "")" }.joined(separator: " ")
        let sourceText = joined.isEmpty ? fileName : joined
        let lower = sourceText.lowercased()

        let baseTitle: String
        if lower.contains("windows 11") || lower.contains("win11") {
            baseTitle = "Windows 11"
        } else if lower.contains("windows 10") || lower.contains("win10") {
            baseTitle = "Windows 10"
        } else if lower.contains("windows server") {
            baseTitle = "Windows Server"
        } else if let first = editions.first {
            baseTitle = first.displayName ?? first.name
        } else {
            baseTitle = "Windows 설치 이미지"
        }

        if architecture == .unknown {
            return baseTitle
        }
        return "\(baseTitle) (\(architecture.displayLabel))"
    }
}
