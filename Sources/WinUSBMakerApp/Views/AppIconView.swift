import AppKit
import SwiftUI

enum AppIconLoader {
    static func loadAppIcon() -> NSImage? {
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: icnsURL) {
            return image
        }
        return nil
    }
}

struct AppIconView: View {
    var size: CGFloat = 42

    var body: some View {
        if let appIcon = AppIconLoader.loadAppIcon() {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            fallbackVectorIcon
                .frame(width: size, height: size)
        }
    }

    private var fallbackVectorIcon: some View {
        let iconSize = size * 0.84
        let cornerRadius = size * 0.19
        let bodyW = size * 0.38
        let bodyH = size * 0.42
        let plugW = size * 0.22
        let plugH = size * 0.14
        let gridSize = size * 0.20
        let gap = size * 0.024
        let paneSize = (gridSize - gap) / 2
        let paneColor = Color(red: 0.06, green: 0.36, blue: 0.80)

        return ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.07, green: 0.45, blue: 0.92),
                            Color(red: 0.03, green: 0.24, blue: 0.62)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: max(1, size * 0.015))
                )
                .frame(width: iconSize, height: iconSize)

            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: size * 0.025, style: .continuous)
                    .fill(Color.white.opacity(0.85))
                    .frame(width: plugW, height: plugH)

                RoundedRectangle(cornerRadius: size * 0.06, style: .continuous)
                    .fill(Color.white.opacity(0.95))
                    .frame(width: bodyW, height: bodyH)
                    .overlay {
                        VStack(spacing: gap) {
                            HStack(spacing: gap) {
                                paneRect(size: paneSize, color: paneColor)
                                paneRect(size: paneSize, color: paneColor)
                            }
                            HStack(spacing: gap) {
                                paneRect(size: paneSize, color: paneColor)
                                paneRect(size: paneSize, color: paneColor)
                            }
                        }
                    }
                    .padding(.top, plugH - size * 0.01)
            }
            .offset(y: size * 0.01)
        }
    }

    private func paneRect(size paneSize: CGFloat, color: Color) -> some View {
        RoundedRectangle(cornerRadius: size * 0.012, style: .continuous)
            .fill(color)
            .frame(width: paneSize, height: paneSize)
    }
}
