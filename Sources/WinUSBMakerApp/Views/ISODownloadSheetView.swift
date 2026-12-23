import AppKit
import SwiftUI
import WebKit

private enum WindowsDownloadPage: String, CaseIterable, Identifiable {
    case windows11 = "Windows 11"
    case windows10 = "Windows 10"

    var id: String { rawValue }

    var url: URL {
        switch self {
        case .windows11:
            return URL(string: "https://www.microsoft.com/ko-kr/software-download/windows11")!
        case .windows10:
            return URL(string: "https://www.microsoft.com/ko-kr/software-download/windows10ISO")!
        }
    }
}

@MainActor
final class ISODownloadWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var viewModel: MainViewModel?

    func show(viewModel: MainViewModel) {
        self.viewModel = viewModel

        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = ISODownloadSheetView(
            viewModel: viewModel,
            onClose: { [weak self] in
                self?.close()
            }
        )
        let hostingController = NSHostingController(rootView: contentView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Windows ISO 다운로드"
        window.minSize = NSSize(width: 720, height: 640)
        window.contentViewController = hostingController
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .aqua)
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = window
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}

struct ISODownloadSheetView: View {
    @Bindable var viewModel: MainViewModel
    let onClose: () -> Void
    @Environment(\.openURL) private var openURL

    @State private var selectedPage: WindowsDownloadPage = .windows11
    @State private var downloader = ISODownloadManager()
    @State private var webController = ISOWebViewController()
    @State private var nonISONoticeMessage: String?
    @State private var detectedMicrosoftBlock = false

    private var showDownloadPanel: Bool {
        downloader.isDownloading || downloader.isCompleted || downloader.errorMessage != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            headerView
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            if detectedMicrosoftBlock && !showDownloadPanel {
                noticeBanner(
                    icon: "shield.slash.fill",
                    tint: .red,
                    message: "Microsoft가 앱 내 브라우저의 요청을 제한했습니다. VPN 또는 iCloud 비공개 릴레이를 잠시 끄거나 기본 브라우저(Safari/Chrome)에서 내려받아 주세요.",
                    actionTitle: "기본 브라우저에서 열기",
                    action: {
                        openURL(webController.currentURL ?? selectedPage.url)
                    },
                    onDismiss: { detectedMicrosoftBlock = false }
                )
            }

            if showDownloadPanel {
                downloadStatusView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            } else {
                browserView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            footerView
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
        }
        .font(AppFont.body)
        .frame(minWidth: 720, minHeight: 640)
        .background(AppTheme.canvasBackground)
        .preferredColorScheme(.light)
        .alert("Windows ISO 파일이 아닙니다", isPresented: Binding(
            get: { nonISONoticeMessage != nil },
            set: { if !$0 { nonISONoticeMessage = nil } }
        )) {
            Button("확인") {
                nonISONoticeMessage = nil
            }
        } message: {
            Text(nonISONoticeMessage ?? "")
        }
        .onDisappear {
            downloader.cancelDownload()
        }
    }

    private func noticeBanner(
        icon: String,
        tint: Color,
        message: String,
        actionTitle: String?,
        action: (() -> Void)?,
        onDismiss: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(message)
                .font(AppFont.caption)
                .foregroundStyle(AppTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(AppFont.captionMedium)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(tint.opacity(0.08))
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Windows ISO 다운로드")
                    .font(AppFont.stepTitle)
                    .foregroundStyle(AppTheme.primaryText)
                Text("Microsoft 공식 페이지에서 에디션과 언어를 선택하면 앱 안에서 바로 다운로드합니다.")
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            if !showDownloadPanel {
                Picker("Windows 버전", selection: $selectedPage) {
                    ForEach(WindowsDownloadPage.allCases) { page in
                        Text(page.rawValue).tag(page)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 210)
                .onChange(of: selectedPage) { _, newValue in
                    detectedMicrosoftBlock = false
                    webController.load(url: newValue.url)
                }
            }

            Button("닫기") {
                downloader.cancelDownload()
                onClose()
            }
            .font(AppFont.bodyStrong)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(AppTheme.canvasBackground)
    }

    // MARK: - Browser

    private var browserView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    detectedMicrosoftBlock = false
                    webController.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!webController.canGoBack)
                .help("뒤로")

                Button {
                    detectedMicrosoftBlock = false
                    webController.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!webController.canGoForward)
                .help("앞으로")

                Button {
                    detectedMicrosoftBlock = false
                    webController.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("새로고침")

                HStack(spacing: 6) {
                    if webController.isLoading {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.green)
                    }
                    Text(webController.currentURLString.isEmpty ? selectedPage.url.absoluteString : webController.currentURLString)
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )

                Button {
                    openURL(webController.currentURL ?? selectedPage.url)
                } label: {
                    Label("브라우저로 열기", systemImage: "arrow.up.right.square")
                        .font(AppFont.captionMedium)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppTheme.canvasBackground)

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            MicrosoftISOWebView(
                initialURL: selectedPage.url,
                controller: webController,
                onISODownloadDetected: { downloadURL, suggestedFileName, cookies, userAgent in
                    detectedMicrosoftBlock = false
                    guard let destinationURL = promptSaveLocation(for: downloadURL, suggestedFileName: suggestedFileName) else {
                        return false
                    }
                    downloader.startDownload(
                        from: downloadURL,
                        destinationURL: destinationURL,
                        cookies: cookies,
                        userAgent: userAgent
                    )
                    return true
                },
                onNonISODownloadBlocked: { fileName in
                    let displayName = fileName.isEmpty ? "실행 파일(.exe)" : fileName
                    nonISONoticeMessage = """
                    '\(displayName)' 파일은 Windows ISO 파일이 아닙니다.

                    macOS에서는 MediaCreationTool(.exe)을 사용할 수 없습니다. 페이지에서 'Windows 11 디스크 이미지(ISO) 다운로드' 항목의 에디션과 언어를 선택해 .iso 파일을 내려받아 주세요.
                    """
                },
                onMicrosoftBlockDetected: {
                    detectedMicrosoftBlock = true
                }
            )
        }
    }

    // MARK: - Download Status View

    private var downloadStatusView: some View {
        VStack(spacing: 18) {
            Spacer()

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    if downloader.isCompleted {
                        Label("다운로드 완료", systemImage: "checkmark.circle.fill")
                            .font(AppFont.cardTitle)
                            .foregroundStyle(.green)
                    } else if downloader.errorMessage != nil {
                        Label("다운로드 실패", systemImage: "exclamationmark.triangle.fill")
                            .font(AppFont.cardTitle)
                            .foregroundStyle(.red)
                    } else {
                        Label("Windows ISO 다운로드 중...", systemImage: "arrow.down.circle.fill")
                            .font(AppFont.cardTitle)
                            .foregroundStyle(AppTheme.primaryText)
                    }

                    Spacer()

                    if downloader.totalBytes > 0 || downloader.isCompleted {
                        Text("\(Int((downloader.progress * 100).rounded()))%")
                            .font(AppFont.progressPercent.monospacedDigit())
                            .foregroundStyle(
                                downloader.isCompleted
                                    ? .green
                                    : (downloader.errorMessage != nil ? .red : Color.accentColor)
                            )
                    }
                }

                Text(downloader.fileName)
                    .font(AppFont.bodyStrong)
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)

                ThickProgressBar(
                    fraction: downloader.isCompleted ? 1.0 : downloader.progress,
                    tint: downloader.isCompleted ? .green : (downloader.errorMessage != nil ? .red : .accentColor)
                )

                HStack {
                    if downloader.totalBytes > 0 {
                        let writtenStr = ByteCountFormatter.string(fromByteCount: downloader.bytesWritten, countStyle: .file)
                        let totalStr = ByteCountFormatter.string(fromByteCount: downloader.totalBytes, countStyle: .file)
                        Text("\(writtenStr) / \(totalStr)")
                    } else if downloader.bytesWritten > 0 {
                        let writtenStr = ByteCountFormatter.string(fromByteCount: downloader.bytesWritten, countStyle: .file)
                        Text("\(writtenStr) 받음")
                    } else if downloader.isDownloading {
                        Text("서버 응답 대기 중...")
                    }

                    Spacer()

                    if downloader.isDownloading {
                        if let speed = downloader.bytesPerSecond, speed > 0 {
                            Text(formatSpeed(speed))
                        }
                        if let eta = downloader.estimatedSecondsRemaining, eta > 1 {
                            Text("· 약 \(formatDuration(eta)) 남음")
                        }
                    }
                }
                .font(AppFont.subtext.monospacedDigit())
                .foregroundStyle(AppTheme.secondaryText)

                if let error = downloader.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(AppFont.subtext)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let savedURL = downloader.downloadedFileURL {
                    Label("저장 위치: \(savedURL.path)", systemImage: "folder.fill")
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(2)
                        .truncationMode(.middle)
                } else if let destURL = downloader.destinationURL {
                    Label("저장 위치: \(destURL.path)", systemImage: "folder")
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: 560)
            .damdaCard(padding: 22)

            Spacer()
        }
    }

    // MARK: - Footer

    private var footerView: some View {
        HStack(spacing: 10) {
            if downloader.isDownloading {
                Text("다운로드가 완료되면 자동으로 1단계에서 이 ISO 파일을 선택할 수 있습니다.")
                    .font(AppFont.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Button("다운로드 취소", role: .cancel) {
                    downloader.reset()
                }
                .font(AppFont.bodyStrong)
                .controlSize(.large)
            } else if downloader.isCompleted, let fileURL = downloader.downloadedFileURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                } label: {
                    Label("Finder에서 보기", systemImage: "folder")
                }
                .font(AppFont.bodyStrong)
                .controlSize(.large)

                Spacer()

                Button {
                    viewModel.selectISO(url: fileURL)
                    onClose()
                } label: {
                    Label("이 ISO 파일 사용하기", systemImage: "checkmark.circle.fill")
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else if downloader.errorMessage != nil {
                Button("웹페이지로 돌아가기") {
                    downloader.reset()
                }
                .font(AppFont.bodyStrong)
                .controlSize(.large)

                Spacer()

                Button("닫기") {
                    downloader.reset()
                    onClose()
                }
                .font(AppFont.bodyStrong)
                .controlSize(.large)
            } else {
                Label("에디션과 언어를 선택하고 '64비트 다운로드'를 누르면 앱 내부 다운로드가 시작됩니다.", systemImage: "info.circle")
                    .font(AppFont.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(AppTheme.canvasBackground)
    }

    private func promptSaveLocation(for url: URL, suggestedFileName: String?) -> URL? {
        let panel = NSSavePanel()
        panel.title = "ISO 파일 저장 위치 선택"
        panel.message = "Windows ISO 파일(약 5~7GB)을 저장할 폴더와 파일 이름을 지정하세요. 용량이 충분한 외장 드라이브를 선택할 수 있습니다."
        panel.prompt = "여기에 저장"
        panel.nameFieldStringValue = ISODownloadManager.resolveFileName(from: url, suggested: suggestedFileName)
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func formatSpeed(_ bytesPerSecond: Double) -> String {
        let mbPerSec = bytesPerSecond / (1024 * 1024)
        return String(format: "%.1f MB/s", mbPerSec)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let mins = total / 60
        let secs = total % 60
        if mins > 0 {
            return "\(mins)분 \(secs)초"
        }
        return "\(secs)초"
    }
}

// MARK: - WKWebView Controller & Representable

@MainActor
@Observable
final class ISOWebViewController {
    weak var webView: WKWebView?
    var canGoBack = false
    var canGoForward = false
    var isLoading = false
    var currentURL: URL?
    var currentURLString: String = ""

    func load(url: URL) {
        webView?.load(URLRequest(url: url))
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reload() {
        webView?.reload()
    }

    func syncState(from webView: WKWebView) {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        isLoading = webView.isLoading
        currentURL = webView.url
        currentURLString = webView.url?.absoluteString ?? ""
    }
}

private struct MicrosoftISOWebView: NSViewRepresentable {
    let initialURL: URL
    let controller: ISOWebViewController
    let onISODownloadDetected: @MainActor (URL, String?, [HTTPCookie], String?) -> Bool
    let onNonISODownloadBlocked: @MainActor (String) -> Void
    let onMicrosoftBlockDetected: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            controller: controller,
            onISODownloadDetected: onISODownloadDetected,
            onNonISODownloadBlocked: onNonISODownloadBlocked,
            onMicrosoftBlockDetected: onMicrosoftBlockDetected
        )
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        // Use a real system WebKit user agent without spoofing mismatched Safari versions.
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true

        controller.webView = webView
        webView.load(URLRequest(url: initialURL))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        controller.webView = nsView
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        private let controller: ISOWebViewController
        private let onISODownloadDetected: @MainActor (URL, String?, [HTTPCookie], String?) -> Bool
        private let onNonISODownloadBlocked: @MainActor (String) -> Void
        private let onMicrosoftBlockDetected: @MainActor () -> Void
        private var lastInterceptedURL: URL?

        init(
            controller: ISOWebViewController,
            onISODownloadDetected: @escaping @MainActor (URL, String?, [HTTPCookie], String?) -> Bool,
            onNonISODownloadBlocked: @escaping @MainActor (String) -> Void,
            onMicrosoftBlockDetected: @escaping @MainActor () -> Void
        ) {
            self.controller = controller
            self.onISODownloadDetected = onISODownloadDetected
            self.onNonISODownloadBlocked = onNonISODownloadBlocked
            self.onMicrosoftBlockDetected = onMicrosoftBlockDetected
        }

        private func isBlockedExecutableOrTool(url: URL?, suggestedFileName: String?) -> String? {
            let candidates = [
                suggestedFileName ?? "",
                url?.lastPathComponent ?? "",
                url?.absoluteString ?? ""
            ]
            for candidate in candidates {
                let lower = candidate.lowercased()
                if lower.contains("mediacreationtool") {
                    return suggestedFileName?.isEmpty == false ? suggestedFileName! : "MediaCreationTool.exe"
                }
            }
            if let suggested = suggestedFileName, !suggested.isEmpty {
                let ext = (suggested as NSString).pathExtension.lowercased()
                if ext == "exe" || ext == "msi" {
                    return suggested
                }
            }
            if let url {
                let ext = url.pathExtension.lowercased()
                if ext == "exe" || ext == "msi" {
                    return url.lastPathComponent
                }
            }
            return nil
        }

        private func isISODownloadURL(_ url: URL) -> Bool {
            let ext = url.pathExtension.lowercased()
            if ext == "iso" { return true }

            let host = url.host?.lowercased() ?? ""
            if host.contains("software.download.prss.microsoft.com")
                || host.contains("software-static.download.prss.microsoft.com") {
                if url.absoluteString.lowercased().contains(".iso") {
                    return true
                }
            }
            return false
        }

        @MainActor
        private func triggerDownload(from webView: WKWebView, url: URL, suggestedFileName: String?) {
            if let blockedName = isBlockedExecutableOrTool(url: url, suggestedFileName: suggestedFileName) {
                onNonISODownloadBlocked(blockedName)
                return
            }

            guard lastInterceptedURL != url else { return }
            lastInterceptedURL = url

            webView.evaluateJavaScript("navigator.userAgent") { [weak self] uaResult, _ in
                let actualUA = uaResult as? String
                webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let didStart = self.onISODownloadDetected(url, suggestedFileName, cookies, actualUA)
                        if !didStart {
                            self.lastInterceptedURL = nil
                        }
                    }
                }
            }
        }

        @MainActor
        private func checkForMicrosoftBlockMessage(in webView: WKWebView) {
            let script = """
            (function() {
                var text = (document.body && document.body.innerText) ? document.body.innerText : '';
                return text.indexOf('715-123130') !== -1 ||
                       text.indexOf('익명 또는 위치 숨김') !== -1 ||
                       text.indexOf('현재 요청을 완료할 수 없습니다') !== -1 ||
                       text.indexOf('We are unable to complete your request at this time') !== -1;
            })();
            """
            webView.evaluateJavaScript(script) { [weak self] result, _ in
                if let isBlocked = result as? Bool, isBlocked {
                    Task { @MainActor [weak self] in
                        self?.onMicrosoftBlockDetected()
                    }
                }
            }
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in controller.syncState(from: webView) }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                controller.syncState(from: webView)
                checkForMicrosoftBlockMessage(in: webView)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            Task { @MainActor in controller.syncState(from: webView) }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            Task { @MainActor in controller.syncState(from: webView) }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url {
                if let blockedName = isBlockedExecutableOrTool(url: url, suggestedFileName: nil) {
                    onNonISODownloadBlocked(blockedName)
                    decisionHandler(.cancel)
                    return
                }
                if isISODownloadURL(url) {
                    triggerDownload(from: webView, url: url, suggestedFileName: url.lastPathComponent)
                    decisionHandler(.cancel)
                    return
                }
                if navigationAction.shouldPerformDownload {
                    triggerDownload(from: webView, url: url, suggestedFileName: nil)
                    decisionHandler(.cancel)
                    return
                }
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
        ) {
            let response = navigationResponse.response
            let suggestedName = response.suggestedFilename

            if let blockedName = isBlockedExecutableOrTool(url: response.url, suggestedFileName: suggestedName) {
                onNonISODownloadBlocked(blockedName)
                decisionHandler(.cancel)
                return
            }

            let isISOByName = suggestedName?.lowercased().hasSuffix(".iso") ?? false
            let isISOByURL = response.url.map { isISODownloadURL($0) } ?? false
            let isBinaryStream = response.mimeType?.lowercased() == "application/octet-stream"

            if let url = response.url, isISOByURL || isISOByName || (isBinaryStream && !navigationResponse.canShowMIMEType) {
                triggerDownload(from: webView, url: url, suggestedFileName: suggestedName)
                decisionHandler(.cancel)
                return
            }

            if !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }

            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
            if let url = download.originalRequest?.url {
                download.cancel { _ in }
                Task { @MainActor in
                    self.triggerDownload(from: webView, url: url, suggestedFileName: nil)
                }
            }
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
            if let url = download.originalRequest?.url {
                download.cancel { _ in }
                Task { @MainActor in
                    self.triggerDownload(from: webView, url: url, suggestedFileName: nil)
                }
            }
        }

        // MARK: WKDownloadDelegate

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping @MainActor (URL?) -> Void
        ) {
            if let blockedName = isBlockedExecutableOrTool(
                url: response.url ?? download.originalRequest?.url,
                suggestedFileName: suggestedFilename
            ) {
                onNonISODownloadBlocked(blockedName)
                completionHandler(nil)
                return
            }

            if let url = response.url ?? download.originalRequest?.url, let webView = controller.webView {
                triggerDownload(from: webView, url: url, suggestedFileName: suggestedFilename)
            }
            completionHandler(nil)
        }

        // MARK: WKUIDelegate

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                if let url = navigationAction.request.url,
                   let blockedName = isBlockedExecutableOrTool(url: url, suggestedFileName: nil) {
                    onNonISODownloadBlocked(blockedName)
                    return nil
                }
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}
