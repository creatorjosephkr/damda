import AppKit
import SwiftUI
import WebKit

struct UpdateAvailableSheetView: View {
    let release: GitHubReleaseInfo
    let currentVersion: String
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 4) {
                    Text("새 버전이 출시되었습니다")
                        .font(AppFont.stepTitle)
                        .foregroundStyle(AppTheme.primaryText)

                    HStack(spacing: 6) {
                        Text("v\(currentVersion)")
                            .font(AppFont.captionMedium.monospacedDigit())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(AppTheme.chipBackground, in: Capsule())
                            .foregroundStyle(AppTheme.secondaryText)

                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.secondaryText)

                        Text("v\(release.version)")
                            .font(AppFont.captionMedium.monospacedDigit())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.16), in: Capsule())
                            .foregroundStyle(Color.green)

                        Text("· \(release.title)")
                            .font(AppFont.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer()
            }

            ReleaseNotesWebView(html: ReleaseNotesHTMLRenderer.renderHTML(from: release.body))
                .frame(minHeight: 240, maxHeight: 340)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AppTheme.insetBorder, lineWidth: 1)
                )

            HStack(spacing: 10) {
                Button("나중에") {
                    onDismiss()
                }
                .font(AppFont.bodyStrong)
                .controlSize(.large)

                Spacer()

                Text("다운로드 하기:")
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.secondaryText)

                Button {
                    NSWorkspace.shared.open(GitHubReleaseInfo.developerBlogDownloadURL)
                    onDismiss()
                } label: {
                    Label("개발자 블로그", systemImage: "safari")
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    NSWorkspace.shared.open(release.releasePageURL)
                    onDismiss()
                } label: {
                    Label("깃허브 저장소", systemImage: "arrow.down.to.line.circle.fill")
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(AppTheme.canvasBackground)
    }
}

private struct ReleaseNotesWebView: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastHTML: String = ""

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
