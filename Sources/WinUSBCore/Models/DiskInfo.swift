import Foundation

/// Represents a partition slice on a physical external disk.
public struct PartitionInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let bsdName: String
    public let devicePath: String
    public let contentType: String
    public let volumeName: String?
    public let mountPoint: String?
    public let size: UInt64

    public init(
        bsdName: String,
        contentType: String,
        volumeName: String? = nil,
        mountPoint: String? = nil,
        size: UInt64 = 0
    ) {
        self.id = bsdName
        self.bsdName = bsdName
        self.devicePath = "/dev/\(bsdName)"
        self.contentType = contentType
        self.volumeName = volumeName
        self.mountPoint = mountPoint
        self.size = size
    }

    public var isEFI: Bool {
        contentType.uppercased() == "EFI"
    }

    public var isMounted: Bool {
        !(mountPoint ?? "").isEmpty
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: size), countStyle: .file)
    }

    public var displayTitle: String {
        if let volumeName, !volumeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return volumeName
        }
        return contentType
    }
}

/// Represents a physical external disk candidate queried from `diskutil`.
public struct DiskInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let bsdName: String
    public let devicePath: String
    public let displayName: String
    public let mediaName: String
    public let busProtocol: String
    public let totalSize: UInt64
    public let isInternal: Bool
    public let isRemovableMedia: Bool
    public let isEjectable: Bool
    public let isWholeDisk: Bool
    public let isPhysical: Bool
    public let isDiskImage: Bool
    public let mountedVolumeNames: [String]
    public let mountPoints: [String]
    public let partitions: [PartitionInfo]
    public let partitionMapType: String?
    public let usbLocationID: String?

    public init(
        bsdName: String,
        displayName: String? = nil,
        mediaName: String,
        busProtocol: String,
        totalSize: UInt64,
        isInternal: Bool,
        isRemovableMedia: Bool,
        isEjectable: Bool,
        isWholeDisk: Bool,
        isPhysical: Bool,
        isDiskImage: Bool,
        mountedVolumeNames: [String] = [],
        mountPoints: [String] = [],
        partitions: [PartitionInfo] = [],
        partitionMapType: String? = nil,
        usbLocationID: String? = nil
    ) {
        self.id = bsdName
        self.bsdName = bsdName
        self.devicePath = "/dev/\(bsdName)"
        self.displayName = displayName ?? DiskInfo.deriveDisplayName(
            ioRegistryEntryName: nil,
            mediaName: mediaName,
            bsdName: bsdName
        )
        self.mediaName = mediaName
        self.busProtocol = busProtocol
        self.totalSize = totalSize
        self.isInternal = isInternal
        self.isRemovableMedia = isRemovableMedia
        self.isEjectable = isEjectable
        self.isWholeDisk = isWholeDisk
        self.isPhysical = isPhysical
        self.isDiskImage = isDiskImage
        self.mountedVolumeNames = mountedVolumeNames
        self.mountPoints = mountPoints
        self.partitions = partitions
        self.partitionMapType = partitionMapType
        self.usbLocationID = usbLocationID
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: totalSize), countStyle: .file)
    }

    public var isRecommendedSize: Bool {
        totalSize >= 8_000_000_000
    }

    public var isExternalSSDLike: Bool {
        !isRemovableMedia
    }

    public var pickerTitle: String {
        "\(displayName) · \(formattedSize) (\(bsdName))"
    }

    public var partitionMapDisplayName: String {
        switch partitionMapType {
        case "GUID_partition_scheme":
            return "GPT"
        case "FDisk_partition_scheme":
            return "MBR"
        case "Apple_partition_scheme":
            return "APM"
        case let value? where !value.isEmpty:
            return value
        default:
            return "알 수 없음"
        }
    }

    /// Derives a clean user-facing drive name from diskutil metadata.
    public static func deriveDisplayName(
        ioRegistryEntryName: String?,
        mediaName: String?,
        bsdName: String
    ) -> String {
        let trimmedIO = ioRegistryEntryName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #" Media$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMedia = mediaName?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let io = trimmedIO, !io.isEmpty {
            if let media = trimmedMedia, !media.isEmpty, media.count > io.count {
                return media
            }
            return io
        }
        if let media = trimmedMedia, !media.isEmpty {
            return media
        }
        return bsdName
    }

    /// Filters disks so internal drives, disk images, non-physical/non-whole disks, and protected system/app mounts are never selectable.
    public static func filterSelectable(
        _ disks: [DiskInfo],
        includeNonRemovableExternal: Bool,
        protectedPaths: [String]
    ) -> [DiskInfo] {
        let normalizedProtected = protectedPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }

        return disks.filter { disk in
            guard !disk.isInternal,
                  disk.isWholeDisk,
                  disk.isPhysical,
                  !disk.isDiskImage else {
                return false
            }

            if !includeNonRemovableExternal && !disk.isRemovableMedia {
                return false
            }

            if disk.hasProtectedMountPoint(protectedPaths: normalizedProtected) {
                return false
            }

            return true
        }
    }

    /// Checks whether any mounted partition on this disk is "/" or an ancestor of a protected path.
    public func hasProtectedMountPoint(protectedPaths: [String]) -> Bool {
        let normalizedProtected = protectedPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        for rawMount in mountPoints {
            let mount = URL(fileURLWithPath: rawMount).standardizedFileURL.path
            if mount == "/" {
                return true
            }
            let prefix = mount.hasSuffix("/") ? mount : mount + "/"
            for protected in normalizedProtected {
                if protected == mount || protected.hasPrefix(prefix) {
                    return true
                }
            }
        }
        return false
    }
}

// MARK: - diskutil plist models & parsers

public struct DiskUtilListPlist: Decodable, Sendable {
    public let allDisksAndPartitions: [DiskEntry]

    enum CodingKeys: String, CodingKey {
        case allDisksAndPartitions = "AllDisksAndPartitions"
    }

    public struct DiskEntry: Decodable, Sendable {
        public let deviceIdentifier: String
        public let content: String?
        public let osInternal: Bool?
        public let partitions: [PartitionEntry]?
        public let apfsPhysicalStores: [APFSPhysicalStore]?
        public let apfsVolumes: [APFSVolume]?

        enum CodingKeys: String, CodingKey {
            case deviceIdentifier = "DeviceIdentifier"
            case content = "Content"
            case osInternal = "OSInternal"
            case partitions = "Partitions"
            case apfsPhysicalStores = "APFSPhysicalStores"
            case apfsVolumes = "APFSVolumes"
        }
    }

    public struct APFSPhysicalStore: Decodable, Sendable {
        public let deviceIdentifier: String

        enum CodingKeys: String, CodingKey {
            case deviceIdentifier = "DeviceIdentifier"
        }
    }

    public struct APFSVolume: Decodable, Sendable {
        public let deviceIdentifier: String
        public let mountPoint: String?
        public let volumeName: String?

        enum CodingKeys: String, CodingKey {
            case deviceIdentifier = "DeviceIdentifier"
            case mountPoint = "MountPoint"
            case volumeName = "VolumeName"
        }
    }

    public struct PartitionEntry: Decodable, Sendable {
        public let deviceIdentifier: String
        public let content: String?
        public let mountPoint: String?
        public let volumeName: String?
        public let size: UInt64?

        enum CodingKeys: String, CodingKey {
            case deviceIdentifier = "DeviceIdentifier"
            case content = "Content"
            case mountPoint = "MountPoint"
            case volumeName = "VolumeName"
            case size = "Size"
        }
    }
}

public struct DiskUtilInfoPlist: Decodable, Sendable {
    public let deviceIdentifier: String
    public let isInternal: Bool?
    public let removable: Bool?
    public let removableMedia: Bool?
    public let ejectable: Bool?
    public let wholeDisk: Bool?
    public let virtualOrPhysical: String?
    public let mediaName: String?
    public let ioRegistryEntryName: String?
    public let busProtocol: String?
    public let totalSize: UInt64?
    public let size: UInt64?
    public let diskImagePath: String?
    public let mountPoint: String?
    public let volumeName: String?

    enum CodingKeys: String, CodingKey {
        case deviceIdentifier = "DeviceIdentifier"
        case isInternal = "Internal"
        case removable = "Removable"
        case removableMedia = "RemovableMedia"
        case ejectable = "Ejectable"
        case wholeDisk = "WholeDisk"
        case virtualOrPhysical = "VirtualOrPhysical"
        case mediaName = "MediaName"
        case ioRegistryEntryName = "IORegistryEntryName"
        case busProtocol = "BusProtocol"
        case totalSize = "TotalSize"
        case size = "Size"
        case diskImagePath = "DiskImagePath"
        case mountPoint = "MountPoint"
        case volumeName = "VolumeName"
    }

    /// Converts parsed `diskutil info -plist` and optional `diskutil list -plist` partitions/APFS volumes into a `DiskInfo`.
    public func toDiskInfo(
        partitions: [DiskUtilListPlist.PartitionEntry] = [],
        partitionMapType: String? = nil,
        extraMountPoints: [String] = [],
        extraVolumeNames: [String] = [],
        usbLocationID: String? = nil
    ) -> DiskInfo {
        var volumeNames: [String] = []
        var mountPoints: [String] = []

        let mappedPartitions: [PartitionInfo] = partitions.map { part in
            if let mp = part.mountPoint, !mp.isEmpty, !mountPoints.contains(mp) {
                mountPoints.append(mp)
            }
            if let vn = part.volumeName, !vn.isEmpty, !volumeNames.contains(vn) {
                volumeNames.append(vn)
            }
            return PartitionInfo(
                bsdName: part.deviceIdentifier,
                contentType: part.content ?? "Unknown",
                volumeName: part.volumeName,
                mountPoint: part.mountPoint,
                size: part.size ?? 0
            )
        }

        for mp in extraMountPoints where !mp.isEmpty && !mountPoints.contains(mp) {
            mountPoints.append(mp)
        }
        for vn in extraVolumeNames where !vn.isEmpty && !volumeNames.contains(vn) {
            volumeNames.append(vn)
        }

        if let mp = mountPoint, !mp.isEmpty, !mountPoints.contains(mp) {
            mountPoints.append(mp)
        }
        if let vn = volumeName, !vn.isEmpty, !volumeNames.contains(vn) {
            volumeNames.append(vn)
        }

        let resolvedSize = totalSize ?? size ?? 0
        let resolvedName = DiskInfo.deriveDisplayName(
            ioRegistryEntryName: ioRegistryEntryName,
            mediaName: mediaName,
            bsdName: deviceIdentifier
        )

        return DiskInfo(
            bsdName: deviceIdentifier,
            displayName: resolvedName,
            mediaName: mediaName ?? deviceIdentifier,
            busProtocol: busProtocol ?? "Unknown",
            totalSize: resolvedSize,
            isInternal: isInternal ?? true,
            isRemovableMedia: (removableMedia ?? false) || (removable ?? false),
            isEjectable: ejectable ?? false,
            isWholeDisk: wholeDisk ?? false,
            isPhysical: virtualOrPhysical == "Physical",
            isDiskImage: diskImagePath != nil,
            mountedVolumeNames: volumeNames,
            mountPoints: mountPoints,
            partitions: mappedPartitions,
            partitionMapType: partitionMapType,
            usbLocationID: usbLocationID
        )
    }
}
