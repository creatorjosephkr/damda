import Darwin
import Foundation
import os

/// Orchestrates the complete safe 6-step Windows UEFI USB creation pipeline.
public enum USBCreationEngine {
    public static func createBootableUSB(
        isoInfo: WindowsISOInfo,
        targetDisk: DiskInfo,
        options: CreationOptions,
        wimlibURL: URL?,
        allowNonRemovableExternal: Bool,
        onProgress: @Sendable @escaping (CreationProgress) -> Void
    ) async throws {
        let sleepPreventer = SleepPreventer()
        sleepPreventer.begin(reason: "담다(damda)가 Windows 설치 USB를 생성하는 중입니다.")
        defer { sleepPreventer.end() }

        let totalBytes = max(isoInfo.totalContentSize, 1)

        onProgress(
            CreationProgress(
                stage: .preparing,
                overallFraction: 0.01,
                stageFraction: 0.2,
                bytesWritten: 0,
                totalBytes: totalBytes,
                detailMessage: "대상 USB 디스크 안전성을 확인하는 중..."
            )
        )

        if isoInfo.needsWIMSplit && wimlibURL == nil {
            throw WinUSBError.wimlibNotFound
        }

        _ = try await DiskManager.validateTargetDisk(
            bsdName: targetDisk.bsdName,
            requiredBytes: isoInfo.totalContentSize,
            allowNonRemovableExternal: allowNonRemovableExternal
        )

        try Task.checkCancellation()

        onProgress(
            CreationProgress(
                stage: .mountingISO,
                overallFraction: 0.03,
                stageFraction: 0.3,
                bytesWritten: 0,
                totalBytes: totalBytes,
                detailMessage: "\(isoInfo.fileName) 이미지를 마운트하는 중..."
            )
        )

        let mountedISO = try await ISOInspector.mountISO(at: isoInfo.isoURL)
        var didDetach = false
        defer {
            if !didDetach {
                let captured = mountedISO
                Task.detached(priority: .utility) {
                    await ISOInspector.detachISO(captured)
                }
            }
        }

        let liveISOInfo = try await ISOInspector.inspectMountedDirectory(
            rootURL: mountedISO.mountPoint,
            isoURL: isoInfo.isoURL,
            isoFileSize: isoInfo.isoFileSize,
            wimlibURL: wimlibURL
        )

        if liveISOInfo.needsWIMSplit && wimlibURL == nil {
            throw WinUSBError.wimlibNotFound
        }

        try Task.checkCancellation()

        onProgress(
            CreationProgress(
                stage: .formattingDisk,
                overallFraction: 0.05,
                stageFraction: 0.2,
                bytesWritten: 0,
                totalBytes: totalBytes,
                detailMessage: "\(targetDisk.displayName) (\(targetDisk.bsdName))를 FAT32(\(options.partitionScheme.diskutilArgument))로 포맷하는 중..."
            )
        )

        let usbMountURL = try await DiskManager.formatDiskFAT32(
            bsdName: targetDisk.bsdName,
            label: options.volumeLabel,
            scheme: options.partitionScheme
        )

        try Task.checkCancellation()

        let needsSplit = liveISOInfo.needsWIMSplit
        let nonWIMBytes = needsSplit
            ? liveISOInfo.totalContentSize - min(liveISOInfo.totalContentSize, liveISOInfo.installImageSize)
            : liveISOInfo.totalContentSize

        // Progress budget:
        // 0.00 - 0.08 : preparing, mounting, formatting
        // 0.08 - 0.98 : copying files + optional WIM split proportional to byte count
        // 0.98 - 1.00 : sync + ISO detach + completion
        let transferStart = 0.08
        let transferSpan = 0.90
        let copyShare = Double(nonWIMBytes) / Double(max(liveISOInfo.totalContentSize, 1))
        let splitShare = 1.0 - copyShare
        let copyStartTime = CFAbsoluteTimeGetCurrent()

        try await FileCopier.copyDirectory(
            from: mountedISO.mountPoint,
            to: usbMountURL,
            excludingRelativePath: needsSplit ? liveISOInfo.installImageRelativePath : nil
        ) { copiedBytes, copyTotalBytes, currentFile in
            let safeTotal = max(copyTotalBytes, 1)
            let stageFraction = Double(copiedBytes) / Double(safeTotal)
            let overall = transferStart + transferSpan * (copyShare * stageFraction)

            let elapsed = max(CFAbsoluteTimeGetCurrent() - copyStartTime, 0.2)
            let speed = Double(copiedBytes) / elapsed
            let remainingBytes = liveISOInfo.totalContentSize > copiedBytes
                ? liveISOInfo.totalContentSize - copiedBytes
                : 0
            let eta: TimeInterval? = speed > 10_000 ? Double(remainingBytes) / speed : nil

            onProgress(
                CreationProgress(
                    stage: .copyingFiles,
                    overallFraction: overall,
                    stageFraction: stageFraction,
                    bytesWritten: copiedBytes,
                    totalBytes: liveISOInfo.totalContentSize,
                    bytesPerSecond: speed,
                    estimatedSecondsRemaining: eta,
                    detailMessage: "복사 중: \(currentFile)"
                )
            )
        }

        try Task.checkCancellation()

        if needsSplit, let wimlibURL {
            let sourceWIM = mountedISO.mountPoint.appendingPathComponent(liveISOInfo.installImageRelativePath)
            let wimRelDir = (liveISOInfo.installImageRelativePath as NSString).deletingLastPathComponent
            let destSWM = usbMountURL
                .appendingPathComponent(wimRelDir, isDirectory: true)
                .appendingPathComponent("install.swm", isDirectory: false)
            let splitStartTime = CFAbsoluteTimeGetCurrent()

            try await WimSplitter.splitWIM(
                wimlibURL: wimlibURL,
                sourceWIM: sourceWIM,
                destinationSWM: destSWM,
                splitSizeMB: options.wimSplitSizeMB
            ) { splitFraction, message in
                let wimWritten = UInt64(Double(liveISOInfo.installImageSize) * splitFraction)
                let totalWritten = min(nonWIMBytes + wimWritten, liveISOInfo.totalContentSize)
                let overall = transferStart + transferSpan * (copyShare + splitShare * splitFraction)

                let elapsed = max(CFAbsoluteTimeGetCurrent() - splitStartTime, 0.2)
                let splitSpeed = Double(wimWritten) / elapsed
                let remainingWIM = liveISOInfo.installImageSize > wimWritten
                    ? liveISOInfo.installImageSize - wimWritten
                    : 0
                let eta: TimeInterval? = splitSpeed > 10_000 ? Double(remainingWIM) / splitSpeed : nil

                onProgress(
                    CreationProgress(
                        stage: .splittingWIM,
                        overallFraction: overall,
                        stageFraction: splitFraction,
                        bytesWritten: totalWritten,
                        totalBytes: liveISOInfo.totalContentSize,
                        bytesPerSecond: splitSpeed > 0 ? splitSpeed : nil,
                        estimatedSecondsRemaining: eta,
                        detailMessage: message
                    )
                )
            }
        }

        try Task.checkCancellation()

        if options.windows11Bypass.isEnabled {
            onProgress(
                CreationProgress(
                    stage: .finalizing,
                    overallFraction: 0.985,
                    stageFraction: 0.25,
                    bytesWritten: liveISOInfo.totalContentSize,
                    totalBytes: liveISOInfo.totalContentSize,
                    detailMessage: "Windows 11 우회 설정(autounattend.xml)을 생성하는 중..."
                )
            )
            _ = try UnattendGenerator.writeIfNeeded(
                to: usbMountURL,
                options: options.windows11Bypass,
                architecture: liveISOInfo.architecture
            )
        }

        onProgress(
            CreationProgress(
                stage: .finalizing,
                overallFraction: 0.99,
                stageFraction: 0.5,
                bytesWritten: liveISOInfo.totalContentSize,
                totalBytes: liveISOInfo.totalContentSize,
                detailMessage: "디스크 버퍼 동기화 및 임시 ISO 마운트를 해제하는 중..."
            )
        )

        Darwin.sync()
        await ISOInspector.detachISO(mountedISO)
        didDetach = true

        onProgress(
            CreationProgress(
                stage: .completed,
                overallFraction: 1.0,
                stageFraction: 1.0,
                bytesWritten: liveISOInfo.totalContentSize,
                totalBytes: liveISOInfo.totalContentSize,
                detailMessage: "Windows UEFI 설치 USB가 성공적으로 생성되었습니다."
            )
        )
    }

    /// Creates one or more bootable Windows UEFI USB drives in parallel while sharing a single ISO mount.
    /// When creating multiple drives and `install.wim` exceeds FAT32's 4 GiB limit, splits once into a
    /// temporary directory (when sufficient space is available) and copies the `.swm` parts to all targets.
    public static func createBootableUSBs(
        isoInfo: WindowsISOInfo,
        targetDisks: [DiskInfo],
        options: CreationOptions,
        wimlibURL: URL?,
        allowNonRemovableExternal: Bool,
        onDiskProgress: @Sendable @escaping (String, CreationProgress) -> Void,
        onDiskFinished: @Sendable @escaping (String, Error?) -> Void
    ) async throws {
        guard !targetDisks.isEmpty else {
            throw WinUSBError.diskValidationFailed("대상 USB 디스크가 선택되지 않았습니다.")
        }

        if targetDisks.count == 1, let singleDisk = targetDisks.first {
            do {
                try await createBootableUSB(
                    isoInfo: isoInfo,
                    targetDisk: singleDisk,
                    options: options,
                    wimlibURL: wimlibURL,
                    allowNonRemovableExternal: allowNonRemovableExternal
                ) { snapshot in
                    onDiskProgress(singleDisk.bsdName, snapshot)
                }
                onDiskFinished(singleDisk.bsdName, nil)
            } catch {
                onDiskFinished(singleDisk.bsdName, error)
                throw error
            }
            return
        }

        let sleepPreventer = SleepPreventer()
        sleepPreventer.begin(reason: "담다(damda)가 Windows 설치 USB \(targetDisks.count)개를 동시에 생성하는 중입니다.")
        defer { sleepPreventer.end() }

        let totalBytes = max(isoInfo.totalContentSize, 1)

        if isoInfo.needsWIMSplit && wimlibURL == nil {
            throw WinUSBError.wimlibNotFound
        }

        for disk in targetDisks {
            onDiskProgress(
                disk.bsdName,
                CreationProgress(
                    stage: .mountingISO,
                    overallFraction: 0.02,
                    stageFraction: 0.3,
                    bytesWritten: 0,
                    totalBytes: totalBytes,
                    detailMessage: "\(isoInfo.fileName) 이미지를 마운트하는 중..."
                )
            )
        }

        let mountedISO = try await ISOInspector.mountISO(at: isoInfo.isoURL)
        var didDetach = false
        defer {
            if !didDetach {
                let captured = mountedISO
                Task.detached(priority: .utility) {
                    await ISOInspector.detachISO(captured)
                }
            }
        }

        let liveISOInfo = try await ISOInspector.inspectMountedDirectory(
            rootURL: mountedISO.mountPoint,
            isoURL: isoInfo.isoURL,
            isoFileSize: isoInfo.isoFileSize,
            wimlibURL: wimlibURL
        )

        if liveISOInfo.needsWIMSplit && wimlibURL == nil {
            throw WinUSBError.wimlibNotFound
        }

        try Task.checkCancellation()

        // Pre-split install.wim once into a temporary directory if there is enough local free space.
        var sharedSWMDir: URL?
        var sharedSWMFiles: [URL] = []
        defer {
            if let sharedSWMDir {
                try? FileManager.default.removeItem(at: sharedSWMDir)
            }
        }

        let needsSplit = liveISOInfo.needsWIMSplit
        let nonWIMBytes = needsSplit
            ? liveISOInfo.totalContentSize - min(liveISOInfo.totalContentSize, liveISOInfo.installImageSize)
            : liveISOInfo.totalContentSize

        let copyShare = Double(nonWIMBytes) / Double(max(liveISOInfo.totalContentSize, 1))
        let splitShare = 1.0 - copyShare

        if needsSplit, let wimlibURL {
            let tempRoot = FileManager.default.temporaryDirectory
            let requiredTempBytes = liveISOInfo.installImageSize + 512 * 1024 * 1024
            let availableTempBytes = availableCapacityBytes(at: tempRoot)

            if availableTempBytes >= requiredTempBytes {
                let tempDir = tempRoot.appendingPathComponent("damda-swm-\(UUID().uuidString)", isDirectory: true)
                let destSWM = tempDir.appendingPathComponent("install.swm", isDirectory: false)
                let sourceWIM = mountedISO.mountPoint.appendingPathComponent(liveISOInfo.installImageRelativePath)

                for disk in targetDisks {
                    onDiskProgress(
                        disk.bsdName,
                        CreationProgress(
                            stage: .splittingWIM,
                            overallFraction: 0.04,
                            stageFraction: 0.0,
                            bytesWritten: 0,
                            totalBytes: liveISOInfo.totalContentSize,
                            detailMessage: "공유용 install.wim을 임시 폴더에 1회 분할 중..."
                        )
                    )
                }

                try await WimSplitter.splitWIM(
                    wimlibURL: wimlibURL,
                    sourceWIM: sourceWIM,
                    destinationSWM: destSWM,
                    splitSizeMB: options.wimSplitSizeMB
                ) { splitFraction, message in
                    let pct = Int((splitFraction * 100).rounded())
                    for disk in targetDisks {
                        onDiskProgress(
                            disk.bsdName,
                            CreationProgress(
                                stage: .splittingWIM,
                                overallFraction: 0.04 + 0.14 * splitFraction,
                                stageFraction: splitFraction,
                                bytesWritten: 0,
                                totalBytes: liveISOInfo.totalContentSize,
                                detailMessage: "공유용 분할 준비 (\(pct)%): \(message)"
                            )
                        )
                    }
                }

                let contents = (try? FileManager.default.contentsOfDirectory(
                    at: tempDir,
                    includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                )) ?? []
                let swms = contents
                    .filter { $0.pathExtension.lowercased() == "swm" }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }

                if !swms.isEmpty {
                    sharedSWMDir = tempDir
                    sharedSWMFiles = swms
                } else {
                    try? FileManager.default.removeItem(at: tempDir)
                }
            }
        }

        try Task.checkCancellation()

        let capturedSharedSWMs = sharedSWMFiles
        let transferStart = capturedSharedSWMs.isEmpty ? 0.06 : 0.20
        let transferSpan = 0.98 - transferStart

        await withTaskGroup(of: Void.self) { group in
            for disk in targetDisks {
                group.addTask {
                    do {
                        onDiskProgress(
                            disk.bsdName,
                            CreationProgress(
                                stage: .preparing,
                                overallFraction: transferStart - 0.02,
                                stageFraction: 0.5,
                                bytesWritten: 0,
                                totalBytes: liveISOInfo.totalContentSize,
                                detailMessage: "디스크 안전성을 확인하는 중..."
                            )
                        )

                        _ = try await DiskManager.validateTargetDisk(
                            bsdName: disk.bsdName,
                            requiredBytes: isoInfo.totalContentSize,
                            allowNonRemovableExternal: allowNonRemovableExternal
                        )

                        try Task.checkCancellation()

                        onDiskProgress(
                            disk.bsdName,
                            CreationProgress(
                                stage: .formattingDisk,
                                overallFraction: transferStart - 0.01,
                                stageFraction: 0.3,
                                bytesWritten: 0,
                                totalBytes: liveISOInfo.totalContentSize,
                                detailMessage: "FAT32(\(options.partitionScheme.diskutilArgument))로 포맷하는 중..."
                            )
                        )

                        let usbMountURL = try await DiskManager.formatDiskFAT32(
                            bsdName: disk.bsdName,
                            label: options.volumeLabel,
                            scheme: options.partitionScheme
                        )

                        try Task.checkCancellation()

                        let copyStartTime = CFAbsoluteTimeGetCurrent()

                        try await FileCopier.copyDirectory(
                            from: mountedISO.mountPoint,
                            to: usbMountURL,
                            excludingRelativePath: needsSplit ? liveISOInfo.installImageRelativePath : nil
                        ) { copiedBytes, copyTotalBytes, currentFile in
                            let safeTotal = max(copyTotalBytes, 1)
                            let stageFraction = Double(copiedBytes) / Double(safeTotal)
                            let overall = transferStart + transferSpan * (copyShare * stageFraction)

                            let elapsed = max(CFAbsoluteTimeGetCurrent() - copyStartTime, 0.2)
                            let speed = Double(copiedBytes) / elapsed
                            let remainingBytes = liveISOInfo.totalContentSize > copiedBytes
                                ? liveISOInfo.totalContentSize - copiedBytes
                                : 0
                            let eta: TimeInterval? = speed > 10_000 ? Double(remainingBytes) / speed : nil

                            onDiskProgress(
                                disk.bsdName,
                                CreationProgress(
                                    stage: .copyingFiles,
                                    overallFraction: overall,
                                    stageFraction: stageFraction,
                                    bytesWritten: copiedBytes,
                                    totalBytes: liveISOInfo.totalContentSize,
                                    bytesPerSecond: speed,
                                    estimatedSecondsRemaining: eta,
                                    detailMessage: "복사 중: \(currentFile)"
                                )
                            )
                        }

                        try Task.checkCancellation()

                        if needsSplit {
                            let wimRelDir = (liveISOInfo.installImageRelativePath as NSString).deletingLastPathComponent
                            let destDir = usbMountURL.appendingPathComponent(wimRelDir, isDirectory: true)
                            let splitStartTime = CFAbsoluteTimeGetCurrent()

                            if !capturedSharedSWMs.isEmpty {
                                try FileCopier.copyFiles(
                                    capturedSharedSWMs,
                                    toDirectory: destDir
                                ) { swmCopied, swmTotal, fileName in
                                    let safeTotal = max(swmTotal, 1)
                                    let stageFraction = Double(swmCopied) / Double(safeTotal)
                                    let totalWritten = min(nonWIMBytes + swmCopied, liveISOInfo.totalContentSize)
                                    let overall = transferStart + transferSpan * (copyShare + splitShare * stageFraction)

                                    let elapsed = max(CFAbsoluteTimeGetCurrent() - splitStartTime, 0.2)
                                    let speed = Double(swmCopied) / elapsed
                                    let remaining = swmTotal > swmCopied ? swmTotal - swmCopied : 0
                                    let eta: TimeInterval? = speed > 10_000 ? Double(remaining) / speed : nil

                                    onDiskProgress(
                                        disk.bsdName,
                                        CreationProgress(
                                            stage: .splittingWIM,
                                            overallFraction: overall,
                                            stageFraction: stageFraction,
                                            bytesWritten: totalWritten,
                                            totalBytes: liveISOInfo.totalContentSize,
                                            bytesPerSecond: speed > 0 ? speed : nil,
                                            estimatedSecondsRemaining: eta,
                                            detailMessage: "분할 파일 복사 중: \(fileName)"
                                        )
                                    )
                                }
                            } else if let wimlibURL {
                                let sourceWIM = mountedISO.mountPoint.appendingPathComponent(liveISOInfo.installImageRelativePath)
                                let destSWM = destDir.appendingPathComponent("install.swm", isDirectory: false)
                                try await WimSplitter.splitWIM(
                                    wimlibURL: wimlibURL,
                                    sourceWIM: sourceWIM,
                                    destinationSWM: destSWM,
                                    splitSizeMB: options.wimSplitSizeMB
                                ) { splitFraction, message in
                                    let wimWritten = UInt64(Double(liveISOInfo.installImageSize) * splitFraction)
                                    let totalWritten = min(nonWIMBytes + wimWritten, liveISOInfo.totalContentSize)
                                    let overall = transferStart + transferSpan * (copyShare + splitShare * splitFraction)

                                    let elapsed = max(CFAbsoluteTimeGetCurrent() - splitStartTime, 0.2)
                                    let splitSpeed = Double(wimWritten) / elapsed
                                    let remainingWIM = liveISOInfo.installImageSize > wimWritten
                                        ? liveISOInfo.installImageSize - wimWritten
                                        : 0
                                    let eta: TimeInterval? = splitSpeed > 10_000 ? Double(remainingWIM) / splitSpeed : nil

                                    onDiskProgress(
                                        disk.bsdName,
                                        CreationProgress(
                                            stage: .splittingWIM,
                                            overallFraction: overall,
                                            stageFraction: splitFraction,
                                            bytesWritten: totalWritten,
                                            totalBytes: liveISOInfo.totalContentSize,
                                            bytesPerSecond: splitSpeed > 0 ? splitSpeed : nil,
                                            estimatedSecondsRemaining: eta,
                                            detailMessage: message
                                        )
                                    )
                                }
                            }
                        }

                        try Task.checkCancellation()

                        if options.windows11Bypass.isEnabled {
                            onDiskProgress(
                                disk.bsdName,
                                CreationProgress(
                                    stage: .finalizing,
                                    overallFraction: 0.985,
                                    stageFraction: 0.25,
                                    bytesWritten: liveISOInfo.totalContentSize,
                                    totalBytes: liveISOInfo.totalContentSize,
                                    detailMessage: "Windows 11 우회 설정(autounattend.xml) 생성 중..."
                                )
                            )
                            _ = try UnattendGenerator.writeIfNeeded(
                                to: usbMountURL,
                                options: options.windows11Bypass,
                                architecture: liveISOInfo.architecture
                            )
                        }

                        onDiskProgress(
                            disk.bsdName,
                            CreationProgress(
                                stage: .finalizing,
                                overallFraction: 0.99,
                                stageFraction: 0.7,
                                bytesWritten: liveISOInfo.totalContentSize,
                                totalBytes: liveISOInfo.totalContentSize,
                                detailMessage: "디스크 버퍼 동기화 중..."
                            )
                        )

                        Darwin.sync()

                        onDiskProgress(
                            disk.bsdName,
                            CreationProgress(
                                stage: .completed,
                                overallFraction: 1.0,
                                stageFraction: 1.0,
                                bytesWritten: liveISOInfo.totalContentSize,
                                totalBytes: liveISOInfo.totalContentSize,
                                detailMessage: "완료되었습니다. 지금 바로 안전 추출할 수 있습니다."
                            )
                        )
                        onDiskFinished(disk.bsdName, nil)
                    } catch is CancellationError {
                        onDiskFinished(disk.bsdName, WinUSBError.cancelled)
                    } catch {
                        onDiskFinished(disk.bsdName, error)
                    }
                }
            }
        }

        await ISOInspector.detachISO(mountedISO)
        didDetach = true
    }

    private static func availableCapacityBytes(at url: URL) -> UInt64 {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return UInt64(important)
        }
        if let normal = values?.volumeAvailableCapacity, normal > 0 {
            return UInt64(normal)
        }
        return 0
    }
}

/// Reusable creation session that keeps one ISO mount and optional pre-split `.swm` files alive
/// so additional hot-plugged USB drives can start immediately and run truly in parallel.
public final class USBCreationSession: @unchecked Sendable {
    public let liveISOInfo: WindowsISOInfo
    public let options: CreationOptions
    public let wimlibURL: URL?
    public let allowNonRemovableExternal: Bool

    private let mountedISO: ISOInspector.MountedISO
    private let sharedSWMDir: URL?
    private let sharedSWMFiles: [URL]
    private let nonWIMBytes: UInt64
    private let copyShare: Double
    private let splitShare: Double
    private let sleepPreventer: SleepPreventer
    private let stateLock = OSAllocatedUnfairLock(initialState: false) // isClosed

    private init(
        mountedISO: ISOInspector.MountedISO,
        liveISOInfo: WindowsISOInfo,
        options: CreationOptions,
        wimlibURL: URL?,
        allowNonRemovableExternal: Bool,
        sharedSWMDir: URL?,
        sharedSWMFiles: [URL],
        sleepPreventer: SleepPreventer
    ) {
        self.mountedISO = mountedISO
        self.liveISOInfo = liveISOInfo
        self.options = options
        self.wimlibURL = wimlibURL
        self.allowNonRemovableExternal = allowNonRemovableExternal
        self.sharedSWMDir = sharedSWMDir
        self.sharedSWMFiles = sharedSWMFiles
        self.sleepPreventer = sleepPreventer

        let needsSplit = liveISOInfo.needsWIMSplit
        self.nonWIMBytes = needsSplit
            ? liveISOInfo.totalContentSize - min(liveISOInfo.totalContentSize, liveISOInfo.installImageSize)
            : liveISOInfo.totalContentSize
        self.copyShare = Double(self.nonWIMBytes) / Double(max(liveISOInfo.totalContentSize, 1))
        self.splitShare = 1.0 - self.copyShare
    }

    public static func prepare(
        isoInfo: WindowsISOInfo,
        options: CreationOptions,
        wimlibURL: URL?,
        allowNonRemovableExternal: Bool,
        prepareSharedSplit: Bool,
        onStatus: @Sendable @escaping (Double, String) -> Void
    ) async throws -> USBCreationSession {
        if isoInfo.needsWIMSplit && wimlibURL == nil {
            throw WinUSBError.wimlibNotFound
        }

        let sleepPreventer = SleepPreventer()
        sleepPreventer.begin(reason: "담다(damda)가 Windows 설치 USB를 생성하는 중입니다.")

        onStatus(0.02, "\(isoInfo.fileName) 이미지를 마운트하는 중...")
        let mountedISO: ISOInspector.MountedISO
        do {
            mountedISO = try await ISOInspector.mountISO(at: isoInfo.isoURL)
        } catch {
            sleepPreventer.end()
            throw error
        }

        let liveISOInfo: WindowsISOInfo
        do {
            liveISOInfo = try await ISOInspector.inspectMountedDirectory(
                rootURL: mountedISO.mountPoint,
                isoURL: isoInfo.isoURL,
                isoFileSize: isoInfo.isoFileSize,
                wimlibURL: wimlibURL
            )
            if liveISOInfo.needsWIMSplit && wimlibURL == nil {
                throw WinUSBError.wimlibNotFound
            }
        } catch {
            await ISOInspector.detachISO(mountedISO)
            sleepPreventer.end()
            throw error
        }

        var sharedSWMDir: URL?
        var sharedSWMFiles: [URL] = []

        if prepareSharedSplit, liveISOInfo.needsWIMSplit, let wimlibURL {
            let tempRoot = FileManager.default.temporaryDirectory
            let requiredTempBytes = liveISOInfo.installImageSize + 512 * 1024 * 1024
            let values = try? tempRoot.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
            let availableTempBytes: UInt64 = {
                if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
                    return UInt64(important)
                }
                if let normal = values?.volumeAvailableCapacity, normal > 0 {
                    return UInt64(normal)
                }
                return 0
            }()

            if availableTempBytes >= requiredTempBytes {
                let tempDir = tempRoot.appendingPathComponent("damda-swm-\(UUID().uuidString)", isDirectory: true)
                let destSWM = tempDir.appendingPathComponent("install.swm", isDirectory: false)
                let sourceWIM = mountedISO.mountPoint.appendingPathComponent(liveISOInfo.installImageRelativePath)

                onStatus(0.04, "공유용 install.wim을 임시 폴더에 1회 분할 중...")
                do {
                    try await WimSplitter.splitWIM(
                        wimlibURL: wimlibURL,
                        sourceWIM: sourceWIM,
                        destinationSWM: destSWM,
                        splitSizeMB: options.wimSplitSizeMB
                    ) { splitFraction, message in
                        let pct = Int((splitFraction * 100).rounded())
                        onStatus(0.04 + 0.14 * splitFraction, "공유용 분할 준비 (\(pct)%): \(message)")
                    }

                    let contents = (try? FileManager.default.contentsOfDirectory(
                        at: tempDir,
                        includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                        options: [.skipsHiddenFiles]
                    )) ?? []
                    let swms = contents
                        .filter { $0.pathExtension.lowercased() == "swm" }
                        .sorted { $0.lastPathComponent < $1.lastPathComponent }

                    if !swms.isEmpty {
                        sharedSWMDir = tempDir
                        sharedSWMFiles = swms
                    } else {
                        try? FileManager.default.removeItem(at: tempDir)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: tempDir)
                    await ISOInspector.detachISO(mountedISO)
                    sleepPreventer.end()
                    throw error
                }
            }
        }

        return USBCreationSession(
            mountedISO: mountedISO,
            liveISOInfo: liveISOInfo,
            options: options,
            wimlibURL: wimlibURL,
            allowNonRemovableExternal: allowNonRemovableExternal,
            sharedSWMDir: sharedSWMDir,
            sharedSWMFiles: sharedSWMFiles,
            sleepPreventer: sleepPreventer
        )
    }

    public func writeDisk(
        _ disk: DiskInfo,
        onProgress: @Sendable @escaping (CreationProgress) -> Void
    ) async throws {
        let alreadyClosed = stateLock.withLock { $0 }
        guard !alreadyClosed else {
            throw WinUSBError.cancelled
        }

        let liveISOInfo = self.liveISOInfo
        let nonWIMBytes = self.nonWIMBytes
        let copyShare = self.copyShare
        let splitShare = self.splitShare
        let needsSplit = liveISOInfo.needsWIMSplit
        let transferStart = sharedSWMFiles.isEmpty ? 0.06 : 0.20
        let transferSpan = 0.98 - transferStart

        onProgress(
            CreationProgress(
                stage: .preparing,
                overallFraction: transferStart - 0.02,
                stageFraction: 0.5,
                bytesWritten: 0,
                totalBytes: liveISOInfo.totalContentSize,
                detailMessage: "디스크 안전성을 확인하는 중..."
            )
        )

        _ = try await DiskManager.validateTargetDisk(
            bsdName: disk.bsdName,
            requiredBytes: liveISOInfo.totalContentSize,
            allowNonRemovableExternal: allowNonRemovableExternal
        )

        try Task.checkCancellation()

        onProgress(
            CreationProgress(
                stage: .formattingDisk,
                overallFraction: transferStart - 0.01,
                stageFraction: 0.3,
                bytesWritten: 0,
                totalBytes: liveISOInfo.totalContentSize,
                detailMessage: "FAT32(\(options.partitionScheme.diskutilArgument))로 포맷하는 중..."
            )
        )

        let usbMountURL = try await DiskManager.formatDiskFAT32(
            bsdName: disk.bsdName,
            label: options.volumeLabel,
            scheme: options.partitionScheme
        )

        try Task.checkCancellation()

        let copyStartTime = CFAbsoluteTimeGetCurrent()
        try await FileCopier.copyDirectory(
            from: mountedISO.mountPoint,
            to: usbMountURL,
            excludingRelativePath: needsSplit ? liveISOInfo.installImageRelativePath : nil
        ) { copiedBytes, copyTotalBytes, currentFile in
            let safeTotal = max(copyTotalBytes, 1)
            let stageFraction = Double(copiedBytes) / Double(safeTotal)
            let overall = transferStart + transferSpan * (copyShare * stageFraction)

            let elapsed = max(CFAbsoluteTimeGetCurrent() - copyStartTime, 0.2)
            let speed = Double(copiedBytes) / elapsed
            let remainingBytes = liveISOInfo.totalContentSize > copiedBytes
                ? liveISOInfo.totalContentSize - copiedBytes
                : 0
            let eta: TimeInterval? = speed > 10_000 ? Double(remainingBytes) / speed : nil

            onProgress(
                CreationProgress(
                    stage: .copyingFiles,
                    overallFraction: overall,
                    stageFraction: stageFraction,
                    bytesWritten: copiedBytes,
                    totalBytes: liveISOInfo.totalContentSize,
                    bytesPerSecond: speed,
                    estimatedSecondsRemaining: eta,
                    detailMessage: "복사 중: \(currentFile)"
                )
            )
        }

        try Task.checkCancellation()

        if needsSplit {
            let wimRelDir = (liveISOInfo.installImageRelativePath as NSString).deletingLastPathComponent
            let destDir = usbMountURL.appendingPathComponent(wimRelDir, isDirectory: true)
            let splitStartTime = CFAbsoluteTimeGetCurrent()

            if !sharedSWMFiles.isEmpty {
                try FileCopier.copyFiles(
                    sharedSWMFiles,
                    toDirectory: destDir
                ) { swmCopied, swmTotal, fileName in
                    let safeTotal = max(swmTotal, 1)
                    let stageFraction = Double(swmCopied) / Double(safeTotal)
                    let totalWritten = min(nonWIMBytes + swmCopied, liveISOInfo.totalContentSize)
                    let overall = transferStart + transferSpan * (copyShare + splitShare * stageFraction)

                    let elapsed = max(CFAbsoluteTimeGetCurrent() - splitStartTime, 0.2)
                    let speed = Double(swmCopied) / elapsed
                    let remaining = swmTotal > swmCopied ? swmTotal - swmCopied : 0
                    let eta: TimeInterval? = speed > 10_000 ? Double(remaining) / speed : nil

                    onProgress(
                        CreationProgress(
                            stage: .splittingWIM,
                            overallFraction: overall,
                            stageFraction: stageFraction,
                            bytesWritten: totalWritten,
                            totalBytes: liveISOInfo.totalContentSize,
                            bytesPerSecond: speed > 0 ? speed : nil,
                            estimatedSecondsRemaining: eta,
                            detailMessage: "분할 파일 복사 중: \(fileName)"
                        )
                    )
                }
            } else if let wimlibURL {
                let sourceWIM = mountedISO.mountPoint.appendingPathComponent(liveISOInfo.installImageRelativePath)
                let destSWM = destDir.appendingPathComponent("install.swm", isDirectory: false)
                try await WimSplitter.splitWIM(
                    wimlibURL: wimlibURL,
                    sourceWIM: sourceWIM,
                    destinationSWM: destSWM,
                    splitSizeMB: options.wimSplitSizeMB
                ) { splitFraction, message in
                    let wimWritten = UInt64(Double(liveISOInfo.installImageSize) * splitFraction)
                    let totalWritten = min(nonWIMBytes + wimWritten, liveISOInfo.totalContentSize)
                    let overall = transferStart + transferSpan * (copyShare + splitShare * splitFraction)

                    let elapsed = max(CFAbsoluteTimeGetCurrent() - splitStartTime, 0.2)
                    let splitSpeed = Double(wimWritten) / elapsed
                    let remainingWIM = liveISOInfo.installImageSize > wimWritten
                        ? liveISOInfo.installImageSize - wimWritten
                        : 0
                    let eta: TimeInterval? = splitSpeed > 10_000 ? Double(remainingWIM) / splitSpeed : nil

                    onProgress(
                        CreationProgress(
                            stage: .splittingWIM,
                            overallFraction: overall,
                            stageFraction: splitFraction,
                            bytesWritten: totalWritten,
                            totalBytes: liveISOInfo.totalContentSize,
                            bytesPerSecond: splitSpeed > 0 ? splitSpeed : nil,
                            estimatedSecondsRemaining: eta,
                            detailMessage: message
                        )
                    )
                }
            }
        }

        try Task.checkCancellation()

        if options.windows11Bypass.isEnabled {
            onProgress(
                CreationProgress(
                    stage: .finalizing,
                    overallFraction: 0.985,
                    stageFraction: 0.25,
                    bytesWritten: liveISOInfo.totalContentSize,
                    totalBytes: liveISOInfo.totalContentSize,
                    detailMessage: "Windows 11 우회 설정(autounattend.xml) 생성 중..."
                )
            )
            _ = try UnattendGenerator.writeIfNeeded(
                to: usbMountURL,
                options: options.windows11Bypass,
                architecture: liveISOInfo.architecture
            )
        }

        onProgress(
            CreationProgress(
                stage: .finalizing,
                overallFraction: 0.99,
                stageFraction: 0.7,
                bytesWritten: liveISOInfo.totalContentSize,
                totalBytes: liveISOInfo.totalContentSize,
                detailMessage: "디스크 버퍼 동기화 중..."
            )
        )

        Darwin.sync()

        onProgress(
            CreationProgress(
                stage: .completed,
                overallFraction: 1.0,
                stageFraction: 1.0,
                bytesWritten: liveISOInfo.totalContentSize,
                totalBytes: liveISOInfo.totalContentSize,
                detailMessage: "완료되었습니다. 지금 바로 안전 추출할 수 있습니다."
            )
        )
    }

    public func close() async {
        let shouldClose = stateLock.withLock { closed -> Bool in
            if closed { return false }
            closed = true
            return true
        }
        guard shouldClose else { return }
        if let sharedSWMDir {
            try? FileManager.default.removeItem(at: sharedSWMDir)
        }
        await ISOInspector.detachISO(mountedISO)
        sleepPreventer.end()
    }
}
