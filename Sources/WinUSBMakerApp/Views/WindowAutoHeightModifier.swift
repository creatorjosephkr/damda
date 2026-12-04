import AppKit
import SwiftUI

extension View {
    func measureHeight(onChange: @escaping @MainActor (CGFloat) -> Void) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear
                    .onChange(of: proxy.size.height, initial: true) { _, newHeight in
                        onChange(newHeight)
                    }
            }
        )
    }
}

/// Synchronizes the enclosing NSWindow's vertical frame height to match SwiftUI content height,
/// clamped safely to the current display's visible bounds.
struct WindowHeightSync: NSViewRepresentable {
    let desiredContentHeight: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.setFrameSize(.zero)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let desired = desiredContentHeight
        guard desired > 100 else { return }

        let coordinator = context.coordinator
        guard abs(desired - coordinator.lastAppliedDesiredHeight) > 1.5 else { return }

        DispatchQueue.main.async {
            guard let window = nsView.window else { return }

            let screenFrame = window.screen?.visibleFrame
                ?? NSScreen.main?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            let oldFrame = window.frame
            let titlebarHeight = max(0, oldFrame.height - window.contentLayoutRect.height)
            let maxContentHeight = max(420, screenFrame.height - titlebarHeight - 40)
            let clampedContentHeight = min(max(desired, 340), maxContentHeight)
            let targetWindowHeight = clampedContentHeight + titlebarHeight

            // Preserve top edge when resizing, then clamp inside visible screen bounds
            var newOriginY = oldFrame.maxY - targetWindowHeight
            if newOriginY < screenFrame.minY + 12 {
                newOriginY = screenFrame.minY + 12
            }
            if newOriginY + targetWindowHeight > screenFrame.maxY {
                newOriginY = screenFrame.maxY - targetWindowHeight
            }

            let newFrame = NSRect(
                x: oldFrame.origin.x,
                y: newOriginY,
                width: oldFrame.width,
                height: targetWindowHeight
            )

            let shouldAnimate = coordinator.hasSizedOnce
            coordinator.hasSizedOnce = true
            coordinator.lastAppliedDesiredHeight = desired

            if abs(oldFrame.height - targetWindowHeight) > 1.0 || abs(oldFrame.origin.y - newOriginY) > 1.0 {
                window.setFrame(newFrame, display: true, animate: shouldAnimate)
            }
        }
    }

    final class Coordinator {
        var hasSizedOnce = false
        var lastAppliedDesiredHeight: CGFloat = 0
    }
}
