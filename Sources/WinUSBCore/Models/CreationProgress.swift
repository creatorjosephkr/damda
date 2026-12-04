import Foundation

/// High-level phases of the USB creation workflow.
public enum CreationStage: Int, CaseIterable, Sendable {
    case preparing
    case mountingISO
    case formattingDisk
    case copyingFiles
    case splittingWIM
    case finalizing
    case completed

    public var title: String {
        switch self {
        case .preparing: return "준비 중"
        case .mountingISO: return "ISO 마운트 및 검증"
        case .formattingDisk: return "USB 드라이브 포맷"
        case .copyingFiles: return "설치 파일 복사"
        case .splittingWIM: return "install.wim 분할 복사"
        case .finalizing: return "마무리 및 동기화"
        case .completed: return "완료"
        }
    }
}

/// Real-time progress snapshot published by `USBCreationEngine`.
public struct CreationProgress: Equatable, Sendable {
    public let stage: CreationStage
    public let overallFraction: Double
    public let stageFraction: Double
    public let bytesWritten: UInt64
    public let totalBytes: UInt64
    public let bytesPerSecond: Double?
    public let estimatedSecondsRemaining: TimeInterval?
    public let detailMessage: String

    public init(
        stage: CreationStage,
        overallFraction: Double,
        stageFraction: Double,
        bytesWritten: UInt64,
        totalBytes: UInt64,
        bytesPerSecond: Double? = nil,
        estimatedSecondsRemaining: TimeInterval? = nil,
        detailMessage: String
    ) {
        self.stage = stage
        self.overallFraction = min(max(overallFraction, 0), 1)
        self.stageFraction = min(max(stageFraction, 0), 1)
        self.bytesWritten = bytesWritten
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
        self.estimatedSecondsRemaining = estimatedSecondsRemaining
        self.detailMessage = detailMessage
    }
}
