import SwiftUI

/// Clean White + Cool Light Gray design tokens for 담다 (damda).
enum AppTheme {
    static let canvasBackground = Color.white
    static let cardBackground = Color(red: 0.965, green: 0.969, blue: 0.976)
    static let cardBorder = Color(red: 0.898, green: 0.908, blue: 0.925)
    static let insetBackground = Color.white
    static let insetBorder = Color(red: 0.875, green: 0.888, blue: 0.910)
    static let divider = Color(red: 0.910, green: 0.918, blue: 0.933)
    static let chipBackground = Color(red: 0.925, green: 0.933, blue: 0.949)
    static let primaryText = Color(red: 0.09, green: 0.10, blue: 0.13)
    static let secondaryText = Color(red: 0.42, green: 0.45, blue: 0.50)
}

/// Larger, highly legible typography scale across 담다 (damda).
enum AppFont {
    static let appTitle = Font.system(size: 24, weight: .bold)
    static let stepTitle = Font.system(size: 20, weight: .bold)
    static let stepBadge = Font.system(size: 13, weight: .bold)
    static let cardTitle = Font.system(size: 16, weight: .semibold)
    static let bodyStrong = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 15, weight: .regular)
    static let subtext = Font.system(size: 13.5, weight: .regular)
    static let caption = Font.system(size: 13, weight: .regular)
    static let captionMedium = Font.system(size: 13, weight: .medium)
    static let monoBody = Font.system(size: 15, weight: .medium, design: .monospaced)
    static let monoCaption = Font.system(size: 13, weight: .regular, design: .monospaced)
    static let progressPercent = Font.system(size: 32, weight: .bold, design: .rounded)
}

struct DamdaCardModifier: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AppTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
    }
}

struct DamdaInsetModifier: ViewModifier {
    var padding: CGFloat = 12
    var cornerRadius: CGFloat = 10

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppTheme.insetBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(AppTheme.insetBorder, lineWidth: 1)
            )
    }
}

extension View {
    func damdaCard(padding: CGFloat = 16) -> some View {
        modifier(DamdaCardModifier(padding: padding))
    }

    func damdaInset(padding: CGFloat = 12, cornerRadius: CGFloat = 10) -> some View {
        modifier(DamdaInsetModifier(padding: padding, cornerRadius: cornerRadius))
    }
}
