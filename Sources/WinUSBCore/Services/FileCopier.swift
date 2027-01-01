import Foundation

/// Recursively copies ISO contents to a FAT32 destination via buffered I/O without AppleDouble (`._*`) metadata clutter.
public enum FileCopier {
    private static let chunkSize = 1024 * 1024 // 1 MiB
    private static let ignoredTopLevelNames: Set<String> = [
        ".Spotlight-V100",
        ".Trashes",
        ".fseventsd",
        ".TemporaryItems"
    ]

    private struct FileItem: Sendable {
        let sourceURL: URL
        let destinationURL: URL
        let relativePath: String
        let size: UInt64
    }

    public static func copyDirectory(
        from sourceRoot: URL,
        to destinationRoot: URL,
        excludingRelativePath: String? = nil,
        onProgress: @Sendable (UInt64, UInt64, String) -> Void
    ) async throws {
        let fm = FileManager.default
        let standardizedSource = sourceRoot.standardizedFileURL
        let standardizedDest = destinationRoot.standardizedFileURL
        let normalizedExclusion = excludingRelativePath?
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .lowercased()

        guard let enumerator = fm.enumerator(
            at: standardizedSource,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: []
        ) else {
            throw WinUSBError.fileCopyFailed("원본 디렉터리를 열 수 없습니다: \(standardizedSource.path)")
        }

        var directories: [URL] = []
        var files: [FileItem] = []
        var totalBytes: UInt64 = 0

        let sourcePathPrefix = standardizedSource.path.hasSuffix("/")
            ? standardizedSource.path
            : standardizedSource.path + "/"

        while let itemURL = enumerator.nextObject() as? URL {
            try Task.checkCancellation()

            let itemPath = itemURL.standardizedFileURL.path
            let relativePath: String
            if itemPath.hasPrefix(sourcePathPrefix) {
                relativePath = String(itemPath.dropFirst(sourcePathPrefix.count))
            } else {
                relativePath = itemURL.lastPathComponent
            }

            if let firstComponent = relativePath.split(separator: "/").first.map(String.init),
               ignoredTopLevelNames.contains(firstComponent) {
                enumerator.skipDescendants()
                continue
            }

            let values = try itemURL.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])

            if values.isSymbolicLink == true {
                continue
            }

            if values.isDirectory == true {
                directories.append(standardizedDest.appendingPathComponent(relativePath, isDirectory: true))
                continue
            }

            guard values.isRegularFile == true else { continue }

            if let exclusion = normalizedExclusion, relativePath.lowercased() == exclusion {
                continue
            }

            let fileSize = UInt64(max(values.fileSize ?? 0, 0))
            totalBytes += fileSize
            files.append(
                FileItem(
                    sourceURL: itemURL,
                    destinationURL: standardizedDest.appendingPathComponent(relativePath, isDirectory: false),
                    relativePath: relativePath,
                    size: fileSize
                )
            )
        }

        // Create directory hierarchy first
        for dirURL in directories {
            try Task.checkCancellation()
            try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
        }

        var bytesCopied: UInt64 = 0
        var lastReportTime = CFAbsoluteTimeGetCurrent()

        onProgress(0, totalBytes, "파일 복사 시작")

        for item in files {
            try Task.checkCancellation()

            let parentDir = item.destinationURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: parentDir.path) {
                try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            }

            if fm.fileExists(atPath: item.destinationURL.path) {
                try fm.removeItem(at: item.destinationURL)
            }

            guard fm.createFile(atPath: item.destinationURL.path, contents: nil) else {
                throw WinUSBError.fileCopyFailed("대상 파일을 생성할 수 없습니다: \(item.relativePath)")
            }

            do {
                let reader = try FileHandle(forReadingFrom: item.sourceURL)
                let writer = try FileHandle(forWritingTo: item.destinationURL)
                defer {
                    try? reader.close()
                    try? writer.close()
                }

                while true {
                    try Task.checkCancellation()
                    guard let chunk = try reader.read(upToCount: chunkSize), !chunk.isEmpty else {
                        break
                    }
                    try writer.write(contentsOf: chunk)
                    bytesCopied += UInt64(chunk.count)

                    let now = CFAbsoluteTimeGetCurrent()
                    if now - lastReportTime >= 0.1 {
                        lastReportTime = now
                        onProgress(bytesCopied, totalBytes, item.relativePath)
                    }
                }
            } catch let error as WinUSBError {
                throw error
            } catch is CancellationError {
                throw WinUSBError.cancelled
            } catch {
                throw WinUSBError.fileCopyFailed("\(item.relativePath): \(error.localizedDescription)")
            }
        }

        onProgress(totalBytes, totalBytes, "파일 복사 완료")
    }

    /// Copies a list of source files into `destinationDirectory` with buffered I/O and progress updates.
    public static func copyFiles(
        _ sourceFiles: [URL],
        toDirectory destinationDirectory: URL,
        onProgress: @Sendable (UInt64, UInt64, String) -> Void
    ) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: destinationDirectory.path) {
            try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        }

        var items: [FileItem] = []
        var totalBytes: UInt64 = 0
        for fileURL in sourceFiles {
            let values = try fileURL.resourceValues(forKeys: [.fileSizeKey])
            let size = UInt64(max(values.fileSize ?? 0, 0))
            totalBytes += size
            items.append(
                FileItem(
                    sourceURL: fileURL,
                    destinationURL: destinationDirectory.appendingPathComponent(fileURL.lastPathComponent, isDirectory: false),
                    relativePath: fileURL.lastPathComponent,
                    size: size
                )
            )
        }

        var bytesCopied: UInt64 = 0
        var lastReportTime = CFAbsoluteTimeGetCurrent()

        for item in items {
            try Task.checkCancellation()

            if fm.fileExists(atPath: item.destinationURL.path) {
                try fm.removeItem(at: item.destinationURL)
            }

            guard fm.createFile(atPath: item.destinationURL.path, contents: nil) else {
                throw WinUSBError.fileCopyFailed("대상 파일을 생성할 수 없습니다: \(item.relativePath)")
            }

            do {
                let reader = try FileHandle(forReadingFrom: item.sourceURL)
                let writer = try FileHandle(forWritingTo: item.destinationURL)
                defer {
                    try? reader.close()
                    try? writer.close()
                }

                while true {
                    try Task.checkCancellation()
                    guard let chunk = try reader.read(upToCount: chunkSize), !chunk.isEmpty else {
                        break
                    }
                    try writer.write(contentsOf: chunk)
                    bytesCopied += UInt64(chunk.count)

                    let now = CFAbsoluteTimeGetCurrent()
                    if now - lastReportTime >= 0.1 {
                        lastReportTime = now
                        onProgress(bytesCopied, totalBytes, item.relativePath)
                    }
                }
            } catch let error as WinUSBError {
                throw error
            } catch is CancellationError {
                throw WinUSBError.cancelled
            } catch {
                throw WinUSBError.fileCopyFailed("\(item.relativePath): \(error.localizedDescription)")
            }
        }

        onProgress(totalBytes, totalBytes, "분할 파일 복사 완료")
    }
}
