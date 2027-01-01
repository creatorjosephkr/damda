import AppKit
import SwiftUI

@main
struct WinUSBMakerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = MainViewModel()

    var body: some Scene {
        Window("담다 (damda)", id: "main") {
            ContentView(viewModel: viewModel)
                .preferredColorScheme(.light)
                .onAppear {
                    let vm = viewModel
                    appDelegate.isBusyProvider = { [weak vm] in
                        vm?.isBusy ?? false
                    }
                    appDelegate.cleanupHandler = { [weak vm] in
                        guard let vm else { return }
                        await vm.cleanupForTermination()
                    }
                    if !appDelegate.isDuplicateInstance {
                        viewModel.start()
                    }
                }
        }
        .defaultSize(width: 640, height: 560)
        .windowToolbarStyle(.unifiedCompact(showsTitle: true))
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("담다에 관하여") {
                    let credits = NSMutableAttributedString(
                        string: "Mac OS에서 Windows 10/11 USB 설치 디스크 제작\n",
                        attributes: [
                            .font: NSFont.systemFont(ofSize: 12),
                            .foregroundColor: NSColor.labelColor,
                            .paragraphStyle: {
                                let style = NSMutableParagraphStyle()
                                style.alignment = .center
                                style.lineSpacing = 4
                                return style
                            }()
                        ]
                    )
                    NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
                }
            }

            CommandGroup(after: .appInfo) {
                Button("업데이트 확인...") {
                    Task { await viewModel.checkForUpdates(manual: true) }
                }
                Divider()
                Button("개발자 블로그") {
                    if let url = URL(string: "https://blog.naver.com/josephk1010") {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("개발자 GitHub 저장소") {
                    if let url = URL(string: "https://github.com/creatorjosephkr/damda") {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("개발자 후원하기") {
                    viewModel.showSponsorSheet = true
                }
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var isBusyProvider: (() -> Bool)?
    var cleanupHandler: (@MainActor () async -> Void)?
    private var isTerminatingWithCleanup = false
    var isDuplicateInstance = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID ?? "")
            .filter { $0.processIdentifier != currentPID && !$0.isTerminated }

        if let existing = others.first {
            isDuplicateInstance = true
            existing.activate(options: [.activateAllWindows])
            NSApp.terminate(nil)
            return
        }

        NSApp.appearance = NSAppearance(named: .aqua)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isDuplicateInstance {
            return .terminateNow
        }

        if isTerminatingWithCleanup {
            return .terminateLater
        }

        if isBusyProvider?() == true {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "담다(damda)에서 USB 작업이 진행 중입니다."
            alert.informativeText = "지금 종료하면 임시 ISO 마운트와 작업 파일은 정리되지만, 진행 중인 USB 드라이브는 불완전한 상태로 남을 수 있습니다. 정말 종료하시겠습니까?"
            alert.addButton(withTitle: "계속 진행")
            alert.addButton(withTitle: "강제 종료")

            let response = alert.runModal()
            guard response == .alertSecondButtonReturn else {
                return .terminateCancel
            }
        }

        guard let cleanupHandler else {
            return .terminateNow
        }

        isTerminatingWithCleanup = true
        Task { @MainActor in
            await cleanupHandler()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
