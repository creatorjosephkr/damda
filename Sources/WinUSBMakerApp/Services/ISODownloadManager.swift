import Foundation
import Observation

@MainActor
@Observable
final class ISODownloadManager {
    var isDownloading = false
    var isCompleted = false
    var progress: Double = 0
    var bytesWritten: Int64 = 0
    var totalBytes: Int64 = 0
    var bytesPerSecond: Double?
    var estimatedSecondsRemaining: TimeInterval?
    var fileName: String = ""
    var destinationURL: URL?
    var downloadedFileURL: URL?
    var errorMessage: String?

    private var session: URLSession?
    private var dataTask: URLSessionDataTask?
    private var delegateProxy: StreamingDownloadProxy?
    private var lastSampleTime: Date?
    private var lastSampleBytes: Int64 = 0
    private var smoothedSpeed: Double?

    func startDownload(
        from url: URL,
        destinationURL: URL,
        cookies: [HTTPCookie] = [],
        userAgent: String? = nil
    ) {
        cancelDownload()

        let partialURL = destinationURL.appendingPathExtension("download")

        fileName = destinationURL.lastPathComponent
        self.destinationURL = destinationURL
        downloadedFileURL = nil
        errorMessage = nil
        isCompleted = false
        isDownloading = true
        progress = 0
        bytesWritten = 0
        totalBytes = 0
        bytesPerSecond = nil
        estimatedSecondsRemaining = nil
        lastSampleTime = Date()
        lastSampleBytes = 0
        smoothedSpeed = nil

        let config = URLSessionConfiguration.default
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 60 * 60 * 6
        config.urlCache = nil

        if !cookies.isEmpty, let cookieStorage = config.httpCookieStorage {
            for cookie in cookies {
                cookieStorage.setCookie(cookie)
            }
        }

        let proxy = StreamingDownloadProxy(
            partialURL: partialURL,
            finalURL: destinationURL,
            onProgress: { [weak self] written, total in
                Task { @MainActor [weak self] in
                    self?.handleProgress(bytesWritten: written, totalBytes: total)
                }
            },
            onFinished: { [weak self] savedURL in
                Task { @MainActor [weak self] in
                    self?.handleCompletion(fileURL: savedURL)
                }
            },
            onError: { [weak self] error in
                Task { @MainActor [weak self] in
                    let nsError = error as NSError
                    if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                        return
                    }
                    self?.handleError(message: error.localizedDescription)
                }
            }
        )

        let session = URLSession(configuration: config, delegate: proxy, delegateQueue: nil)
        self.delegateProxy = proxy
        self.session = session

        var request = URLRequest(url: url)
        request.setValue("https://www.microsoft.com/", forHTTPHeaderField: "Referer")
        if let userAgent, !userAgent.isEmpty {
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }

        let task = session.dataTask(with: request)
        self.dataTask = task
        task.resume()
    }

    func cancelDownload() {
        dataTask?.cancel()
        dataTask = nil
        delegateProxy?.cleanupPartialFile()
        session?.invalidateAndCancel()
        session = nil
        delegateProxy = nil
        isDownloading = false
        bytesPerSecond = nil
        estimatedSecondsRemaining = nil
    }

    func reset() {
        cancelDownload()
        isCompleted = false
        progress = 0
        bytesWritten = 0
        totalBytes = 0
        fileName = ""
        destinationURL = nil
        downloadedFileURL = nil
        errorMessage = nil
    }

    private func handleProgress(bytesWritten: Int64, totalBytes: Int64) {
        guard isDownloading else { return }
        self.bytesWritten = bytesWritten
        self.totalBytes = max(totalBytes, 0)
        if totalBytes > 0 {
            self.progress = min(max(Double(bytesWritten) / Double(totalBytes), 0), 1)
        }

        let now = Date()
        if let lastTime = lastSampleTime {
            let elapsed = now.timeIntervalSince(lastTime)
            if elapsed >= 0.4 {
                let deltaBytes = bytesWritten - lastSampleBytes
                if deltaBytes >= 0 {
                    let instantSpeed = Double(deltaBytes) / elapsed
                    if let prev = smoothedSpeed {
                        smoothedSpeed = prev * 0.65 + instantSpeed * 0.35
                    } else {
                        smoothedSpeed = instantSpeed
                    }
                    bytesPerSecond = smoothedSpeed
                    if let speed = smoothedSpeed, speed > 0, totalBytes > bytesWritten {
                        estimatedSecondsRemaining = Double(totalBytes - bytesWritten) / speed
                    } else {
                        estimatedSecondsRemaining = nil
                    }
                }
                lastSampleTime = now
                lastSampleBytes = bytesWritten
            }
        }
    }

    private func handleCompletion(fileURL: URL) {
        session?.finishTasksAndInvalidate()
        session = nil
        dataTask = nil
        delegateProxy = nil
        isDownloading = false
        isCompleted = true
        progress = 1.0
        downloadedFileURL = fileURL
        bytesPerSecond = nil
        estimatedSecondsRemaining = nil
    }

    private func handleError(message: String) {
        session?.invalidateAndCancel()
        session = nil
        dataTask = nil
        delegateProxy = nil
        isDownloading = false
        isCompleted = false
        errorMessage = message
        bytesPerSecond = nil
        estimatedSecondsRemaining = nil
    }

    static func resolveFileName(from url: URL, suggested: String?) -> String {
        if let suggested, !suggested.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cleaned = suggested.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.lowercased().hasSuffix(".iso") ? cleaned : "\(cleaned).iso"
        }
        let last = url.lastPathComponent
        if !last.isEmpty && last.lowercased().hasSuffix(".iso") {
            return last
        }
        return "Windows.iso"
    }
}

/// Streams HTTP response bytes directly to the user-selected destination directory
/// so large ISO downloads never consume space on the main disk's temp directory.
private final class StreamingDownloadProxy: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let partialURL: URL
    private let finalURL: URL
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let onFinished: @Sendable (URL) -> Void
    private let onError: @Sendable (Error) -> Void

    private let lock = NSLock()
    private var fileHandle: FileHandle?
    private var expectedBytes: Int64 = 0
    private var receivedBytes: Int64 = 0
    private var writeError: Error?
    private var didFinishCleanly = false

    init(
        partialURL: URL,
        finalURL: URL,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void,
        onFinished: @escaping @Sendable (URL) -> Void,
        onError: @escaping @Sendable (Error) -> Void
    ) {
        self.partialURL = partialURL
        self.finalURL = finalURL
        self.onProgress = onProgress
        self.onFinished = onFinished
        self.onError = onError
    }

    func cleanupPartialFile() {
        lock.lock()
        let handle = fileHandle
        fileHandle = nil
        let shouldDelete = !didFinishCleanly
        lock.unlock()

        try? handle?.close()
        if shouldDelete {
            try? FileManager.default.removeItem(at: partialURL)
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let err = NSError(
                domain: "ISODownloadManager",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "서버가 다운로드를 거부했습니다 (HTTP \(http.statusCode))."]
            )
            onError(err)
            completionHandler(.cancel)
            return
        }

        let fm = FileManager.default
        do {
            let parentDir = partialURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: parentDir.path) {
                try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            }
            if fm.fileExists(atPath: partialURL.path) {
                try fm.removeItem(at: partialURL)
            }
            guard fm.createFile(atPath: partialURL.path, contents: nil) else {
                throw NSError(
                    domain: "ISODownloadManager",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "선택한 폴더에 파일을 생성할 수 없습니다. 쓰기 권한을 확인하세요."]
                )
            }
            let handle = try FileHandle(forWritingTo: partialURL)

            lock.lock()
            fileHandle = handle
            expectedBytes = max(response.expectedContentLength, 0)
            receivedBytes = 0
            lock.unlock()

            onProgress(0, max(response.expectedContentLength, 0))
            completionHandler(.allow)
        } catch {
            lock.lock()
            writeError = error
            lock.unlock()
            onError(error)
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard let handle = fileHandle, writeError == nil else {
            lock.unlock()
            return
        }
        do {
            try handle.write(contentsOf: data)
            receivedBytes += Int64(data.count)
            let written = receivedBytes
            let total = expectedBytes
            lock.unlock()
            onProgress(written, total)
        } catch {
            writeError = error
            lock.unlock()
            dataTask.cancel()
            cleanupPartialFile()
            onError(NSError(
                domain: "ISODownloadManager",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: "파일 저장 중 오류가 발생했습니다 (디스크 용량 확인): \(error.localizedDescription)"]
            ))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let handle = fileHandle
        fileHandle = nil
        let existingWriteError = writeError
        lock.unlock()

        try? handle?.close()

        if existingWriteError != nil {
            try? FileManager.default.removeItem(at: partialURL)
            return
        }

        if let error {
            try? FileManager.default.removeItem(at: partialURL)
            onError(error)
            return
        }

        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: finalURL.path) {
                try fm.removeItem(at: finalURL)
            }
            try fm.moveItem(at: partialURL, to: finalURL)
            lock.lock()
            didFinishCleanly = true
            lock.unlock()
            onFinished(finalURL)
        } catch {
            try? FileManager.default.removeItem(at: partialURL)
            onError(NSError(
                domain: "ISODownloadManager",
                code: -4,
                userInfo: [NSLocalizedDescriptionKey: "다운로드한 파일을 최종 위치로 옮기지 못했습니다: \(error.localizedDescription)"]
            ))
        }
    }
}
