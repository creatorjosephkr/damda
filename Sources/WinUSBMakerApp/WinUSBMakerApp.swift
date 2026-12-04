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
                    viewModel.start()
                }
        }
        .defaultSize(width: 640, height: 560)
        .windowToolbarStyle(.unifiedCompact(showsTitle: true))
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var isBusyProvider: (() -> Bool)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard isBusyProvider?() == true else {
            return .terminateNow
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "담다(damda)에서 USB 작업이 진행 중입니다."
        alert.informativeText = "지금 종료하면 USB 드라이브가 불완전한 상태로 남을 수 있습니다. 정말 종료하시겠습니까?"
        alert.addButton(withTitle: "계속 진행")
        alert.addButton(withTitle: "강제 종료")

        let response = alert.runModal()
        return response == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}
