import Foundation

/// Supported UEFI Windows installer CPU architectures.
public enum WindowsArchitecture: String, Equatable, Hashable, Sendable {
    case x64
    case arm64
    case unknown

    public var displayLabel: String {
        switch self {
        case .x64: return "x64"
        case .arm64: return "ARM64"
        case .unknown: return "알 수 없음"
        }
    }
}

/// Edition entry parsed from `wimlib-imagex info`.
public struct WindowsImageEdition: Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let displayName: String?
    public let architecture: String?

    public init(id: Int, name: String, displayName: String? = nil, architecture: String? = nil) {
        self.id = id
        self.name = name
        self.displayName = displayName
        self.architecture = architecture
    }
}

/// Metadata extracted from a validated Windows installation ISO.
public struct WindowsISOInfo: Equatable, Sendable {
    public let isoURL: URL
    public let fileName: String
    public let isoFileSize: UInt64
    public let totalContentSize: UInt64
    public let architecture: WindowsArchitecture
    public let installImageRelativePath: String
    public let installImageSize: UInt64
    public let isWIM: Bool
    public let needsWIMSplit: Bool
    public let editions: [WindowsImageEdition]
    public let summaryTitle: String

    public init(
        isoURL: URL,
        fileName: String,
        isoFileSize: UInt64,
        totalContentSize: UInt64,
        architecture: WindowsArchitecture,
        installImageRelativePath: String,
        installImageSize: UInt64,
        isWIM: Bool,
        needsWIMSplit: Bool,
        editions: [WindowsImageEdition],
        summaryTitle: String
    ) {
        self.isoURL = isoURL
        self.fileName = fileName
        self.isoFileSize = isoFileSize
        self.totalContentSize = totalContentSize
        self.architecture = architecture
        self.installImageRelativePath = installImageRelativePath
        self.installImageSize = installImageSize
        self.isWIM = isWIM
        self.needsWIMSplit = needsWIMSplit
        self.editions = editions
        self.summaryTitle = summaryTitle
    }

    public var formattedContentSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: totalContentSize), countStyle: .file)
    }

    public var formattedInstallImageSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: installImageSize), countStyle: .file)
    }

    public var recommendedVolumeLabel: String? {
        let candidates = [summaryTitle, fileName]
            + editions.map(\.name)
            + editions.compactMap(\.displayName)
        let joined = candidates.joined(separator: " ").lowercased()

        if joined.contains("windows 11") || joined.contains("win11") {
            return "WINDOWS11"
        }
        if joined.contains("windows 10") || joined.contains("win10") {
            return "WINDOWS10"
        }
        return nil
    }
}
