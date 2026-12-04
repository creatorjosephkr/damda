import Foundation

/// Errors emitted across ISO inspection, disk validation, formatting, copying, and WIM splitting.
public enum WinUSBError: LocalizedError, Equatable, Sendable {
    case invalidISO(String)
    case unsupportedOversizedFile(name: String, size: UInt64)
    case wimlibNotFound
    case wimlibFailed(exitCode: Int32, stderr: String)
    case diskValidationFailed(String)
    case insufficientDiskSpace(required: UInt64, available: UInt64)
    case diskFormatFailed(String)
    case mountPointNotFound(String)
    case isoMountFailed(String)
    case fileCopyFailed(String)
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidISO(let detail):
            return "유효한 Windows 설치 ISO 파일이 아닙니다. (\(detail))"
        case .unsupportedOversizedFile(let name, let size):
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(clamping: size), countStyle: .file)
            return "FAT32 단일 파일 크기 제한(4GB)을 초과하는 파일이 포함되어 있습니다: \(name) (\(formatted))"
        case .wimlibNotFound:
            return "4GB 초과 install.wim 분할에 필요한 wimlib-imagex 도구를 찾을 수 없습니다."
        case .wimlibFailed(let exitCode, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty
                ? "WIM 파일 분할 중 오류가 발생했습니다 (종료 코드: \(exitCode))."
                : "WIM 파일 분할 중 오류가 발생했습니다 (종료 코드: \(exitCode)): \(detail)"
        case .diskValidationFailed(let reason):
            return "대상 디스크 안전 검증에 실패했습니다: \(reason)"
        case .insufficientDiskSpace(let required, let available):
            let reqStr = ByteCountFormatter.string(fromByteCount: Int64(clamping: required), countStyle: .file)
            let availStr = ByteCountFormatter.string(fromByteCount: Int64(clamping: available), countStyle: .file)
            return "USB 드라이브 용량이 부족합니다. (필요: \(reqStr), 사용 가능: \(availStr))"
        case .diskFormatFailed(let detail):
            return "USB 드라이브 포맷에 실패했습니다: \(detail)"
        case .mountPointNotFound(let bsdName):
            return "포맷된 USB(\(bsdName))의 마운트 경로를 찾을 수 없습니다."
        case .isoMountFailed(let detail):
            return "ISO 이미지를 마운트할 수 없습니다: \(detail)"
        case .fileCopyFailed(let detail):
            return "설치 파일 복사 중 오류가 발생했습니다: \(detail)"
        case .commandFailed(let command, let exitCode, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty
                ? "명령 실행 실패 (\(command), 종료 코드: \(exitCode))"
                : "명령 실행 실패 (\(command), 종료 코드: \(exitCode)): \(detail)"
        case .cancelled:
            return "사용자에 의해 작업이 취소되었습니다."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .invalidISO:
            return "Microsoft 공식 사이트에서 다운로드한 Windows 10/11 ISO 파일인지 확인하세요."
        case .unsupportedOversizedFile:
            return "install.wim 외의 다른 파일이 4GB를 초과하면 FAT32 UEFI 부팅 USB를 만들 수 없습니다."
        case .wimlibNotFound:
            return "앱 번들 내 Helpers/wimlib-imagex 또는 Homebrew(brew install wimlib)로 설치한 뒤 다시 시도하세요."
        case .wimlibFailed:
            return "USB 드라이브 연결 상태와 남은 용량을 확인한 뒤 다시 시도하세요."
        case .diskValidationFailed:
            return "macOS 내장 디스크나 디스크 이미지는 선택할 수 없습니다. 외장 USB 드라이브를 다시 선택하세요."
        case .insufficientDiskSpace:
            return "8GB 이상의 충분한 용량을 가진 USB 드라이브를 사용하세요."
        case .diskFormatFailed:
            return "다른 앱(Finder, 디스크 유틸리티 등)이 USB를 사용 중이지 않은지 확인하고 USB를 다시 연결해 보세요."
        case .mountPointNotFound:
            return "USB를 분리했다가 다시 연결한 뒤 재시도하세요."
        case .isoMountFailed:
            return "ISO 파일이 손상되지 않았는지 또는 읽기 권한이 있는지 확인하세요."
        case .fileCopyFailed:
            return "USB 케이블 또는 포트 연결 상태를 확인하세요."
        case .commandFailed:
            return "오류 메시지를 확인한 뒤 다시 시도하세요."
        case .cancelled:
            return "기존 USB 데이터가 일부 변경되었을 수 있으므로 다시 포맷해 사용하는 것을 권장합니다."
        }
    }
}
