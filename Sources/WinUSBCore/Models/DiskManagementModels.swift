import Foundation

/// File systems supported by the USB partition & disk formatter.
public enum DiskFileSystem: String, CaseIterable, Identifiable, Sendable {
    case exfat
    case fat32
    case apfs
    case jhfsPlus

    public var id: String { rawValue }

    public var diskutilArgument: String {
        switch self {
        case .exfat: return "ExFAT"
        case .fat32: return "FAT32"
        case .apfs: return "APFS"
        case .jhfsPlus: return "JHFS+"
        }
    }

    public var displayName: String {
        switch self {
        case .exfat: return "ExFAT (Mac/Windows 공용)"
        case .fat32: return "FAT32 (범용 호환, 파일당 4GB 제한)"
        case .apfs: return "APFS (macOS 전용, 최신)"
        case .jhfsPlus: return "Mac OS 확장 (JHFS+)"
        }
    }

    public var shortName: String {
        switch self {
        case .exfat: return "ExFAT"
        case .fat32: return "FAT32"
        case .apfs: return "APFS"
        case .jhfsPlus: return "JHFS+"
        }
    }

    public var maxLabelLength: Int {
        switch self {
        case .exfat, .fat32: return 11
        case .apfs, .jhfsPlus: return 63
        }
    }

    public var requiresGPT: Bool {
        self == .apfs
    }

    public var labelHint: String {
        switch self {
        case .fat32:
            return "영문 대문자, 숫자, '-', '_' 조합으로 최대 11자"
        case .exfat:
            return "최대 11자 (\\ / : * ? \" < > | 제외)"
        case .apfs, .jhfsPlus:
            return "최대 63자 (/ : 제외)"
        }
    }

    public func sanitizeLabel(_ raw: String) -> String {
        switch self {
        case .fat32:
            return CreationOptions.sanitizeFAT32Label(raw)
        case .exfat:
            let forbidden = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
            let filtered = raw.unicodeScalars.filter { !forbidden.contains($0) }
            return String(String(String.UnicodeScalarView(filtered)).prefix(11))
        case .apfs, .jhfsPlus:
            let forbidden = CharacterSet(charactersIn: "/:").union(.controlCharacters)
            let filtered = raw.unicodeScalars.filter { !forbidden.contains($0) }
            return String(String(String.UnicodeScalarView(filtered)).prefix(63))
        }
    }

    public func validateLabel(_ label: String) -> String? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        switch self {
        case .fat32:
            return CreationOptions.validateFAT32Label(label)
        case .exfat:
            if trimmed.isEmpty {
                return "볼륨 이름을 입력하세요."
            }
            if label.count > 11 {
                return "ExFAT 볼륨 이름은 최대 11자까지만 가능합니다."
            }
            let forbidden = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
            if label.unicodeScalars.contains(where: { forbidden.contains($0) }) {
                return "ExFAT 볼륨 이름에 사용할 수 없는 문자가 포함되어 있습니다."
            }
            return nil
        case .apfs, .jhfsPlus:
            if trimmed.isEmpty {
                return "볼륨 이름을 입력하세요."
            }
            if label.count > 63 {
                return "\(shortName) 볼륨 이름은 최대 63자까지만 가능합니다."
            }
            let forbidden = CharacterSet(charactersIn: "/:").union(.controlCharacters)
            if label.unicodeScalars.contains(where: { forbidden.contains($0) }) {
                return "\(shortName) 볼륨 이름에는 '/' 또는 ':' 문자를 사용할 수 없습니다."
            }
            return nil
        }
    }
}

/// Partition entry specification for multi-partition `diskutil partitionDisk`.
public struct PartitionSpec: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var fileSystem: DiskFileSystem
    public var sizePercent: Int

    public init(
        id: UUID = UUID(),
        name: String,
        fileSystem: DiskFileSystem = .exfat,
        sizePercent: Int
    ) {
        self.id = id
        self.name = name
        self.fileSystem = fileSystem
        self.sizePercent = sizePercent
    }

    public static func validate(_ specs: [PartitionSpec], scheme: PartitionScheme) -> String? {
        guard (1...4).contains(specs.count) else {
            return "파티션은 1개에서 최대 4개까지 설정할 수 있습니다."
        }

        for (index, spec) in specs.enumerated() {
            if let labelError = spec.fileSystem.validateLabel(spec.name) {
                return "파티션 \(index + 1): \(labelError)"
            }
            if spec.fileSystem.requiresGPT && scheme != .gpt {
                return "APFS 파일시스템은 GPT 파티션 방식에서만 사용할 수 있습니다."
            }
            if spec.sizePercent < 5 {
                return "파티션 \(index + 1)의 비율은 최소 5% 이상이어야 합니다."
            }
        }

        let total = specs.reduce(0) { $0 + $1.sizePercent }
        if total != 100 {
            return "파티션 비율 합계가 100%여야 합니다 (현재: \(total)%)."
        }

        return nil
    }

    public static func buildDiskutilArguments(
        bsdName: String,
        scheme: PartitionScheme,
        specs: [PartitionSpec]
    ) -> [String] {
        var args = [
            "partitionDisk",
            "/dev/\(bsdName)",
            String(specs.count),
            scheme.diskutilArgument
        ]
        for (index, spec) in specs.enumerated() {
            let sizeArg = (index == specs.count - 1) ? "0" : "\(spec.sizePercent)%"
            args.append(spec.fileSystem.diskutilArgument)
            args.append(spec.name)
            args.append(sizeArg)
        }
        return args
    }
}
