import Darwin
import Foundation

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
}
