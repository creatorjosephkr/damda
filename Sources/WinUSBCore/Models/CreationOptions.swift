import Foundation

/// Partition table options supported by `diskutil eraseDisk`.
public enum PartitionScheme: String, CaseIterable, Identifiable, Sendable {
    case gpt
    case mbr

    public var id: String { rawValue }

    public var diskutilArgument: String {
        switch self {
        case .gpt: return "GPT"
        case .mbr: return "MBR"
        }
    }

    public var displayName: String {
        switch self {
        case .gpt: return "GPT (UEFI 권장)"
        case .mbr: return "MBR (구형 UEFI 호환)"
        }
    }
}

/// Windows 11 installation bypass options written to `autounattend.xml` on the USB root.
public struct Windows11BypassOptions: Equatable, Sendable {
    public var bypassSystemRequirements: Bool
    public var bypassMicrosoftAccount: Bool
    public var skipPrivacyQuestions: Bool

    public init(
        bypassSystemRequirements: Bool = false,
        bypassMicrosoftAccount: Bool = false,
        skipPrivacyQuestions: Bool = false
    ) {
        self.bypassSystemRequirements = bypassSystemRequirements
        self.bypassMicrosoftAccount = bypassMicrosoftAccount
        self.skipPrivacyQuestions = skipPrivacyQuestions
    }

    public var isEnabled: Bool {
        bypassSystemRequirements || bypassMicrosoftAccount || skipPrivacyQuestions
    }

    public var activeSummaryTags: [String] {
        var tags: [String] = []
        if bypassSystemRequirements {
            tags.append("TPM·요구사항 우회")
        }
        if bypassMicrosoftAccount {
            tags.append("로컬 계정 허용")
        }
        if skipPrivacyQuestions {
            tags.append("개인정보 질문 건너뛰기")
        }
        return tags
    }
}

/// User-configurable options for creating the bootable Windows USB drive.
public struct CreationOptions: Equatable, Sendable {
    /// Maximum single file size on FAT32 (4 GiB - 1 byte = 4,294,967,295 bytes).
    public static let fat32MaxFileSize: UInt64 = 4_294_967_295
    /// Default target chunk size in MiB when splitting oversized `install.wim` files.
    public static let defaultWimSplitSizeMB: Int = 3800

    public var partitionScheme: PartitionScheme
    public var volumeLabel: String
    public var wimSplitSizeMB: Int
    public var windows11Bypass: Windows11BypassOptions

    public init(
        partitionScheme: PartitionScheme = .gpt,
        volumeLabel: String = "WININSTALL",
        wimSplitSizeMB: Int = CreationOptions.defaultWimSplitSizeMB,
        windows11Bypass: Windows11BypassOptions = Windows11BypassOptions()
    ) {
        self.partitionScheme = partitionScheme
        self.volumeLabel = volumeLabel
        self.wimSplitSizeMB = wimSplitSizeMB
        self.windows11Bypass = windows11Bypass
    }

    /// Sanitizes an arbitrary string into a valid FAT32 volume label (ASCII uppercase A-Z, 0-9, '-', '_', max 11 chars).
    public static func sanitizeFAT32Label(_ raw: String) -> String {
        let upper = raw.uppercased()
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let filtered = upper.unicodeScalars.filter { allowed.contains($0) }
        return String(String.UnicodeScalarView(filtered)).prefix(11).description
    }

    /// Returns a Korean validation error message if invalid, or `nil` if valid for FAT32 (`MS-DOS`).
    public static func validateFAT32Label(_ label: String) -> String? {
        if label.isEmpty {
            return "볼륨 이름을 입력하세요."
        }
        if label.count > 11 {
            return "FAT32 볼륨 이름은 최대 11자까지만 가능합니다."
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        if label.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "볼륨 이름은 영문 대문자, 숫자, '-', '_'만 사용할 수 있습니다."
        }
        return nil
    }
}
