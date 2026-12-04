import AppKit
import SwiftUI

enum SponAssetLoader {
    static func loadImage(name: String, ext: String, isTemplate: Bool = false) -> NSImage? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "spon"),
            Bundle.main.url(forResource: name, withExtension: ext),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("spon", isDirectory: true)
                .appendingPathComponent("\(name).\(ext)")
        ]

        for case let url? in candidates {
            if FileManager.default.fileExists(atPath: url.path),
               let image = NSImage(contentsOf: url) {
                image.isTemplate = isTemplate
                return image
            }
        }
        return nil
    }
}

struct SponIconView: View {
    var size: CGFloat = 18

    var body: some View {
        if let nsImage = SponAssetLoader.loadImage(name: "spon", ext: "svg", isTemplate: true) {
            Image(nsImage: nsImage)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: size * 0.85))
                .frame(width: size, height: size)
        }
    }
}

struct SponsorSheetView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    private let paypalURL = URL(string: "https://www.paypal.com/paypalme/tech1010?locale.x=ko_KR&country.x=KR")!

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SponIconView(size: 26)
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 3) {
                    Text("개발자 후원하기")
                        .font(AppFont.stepTitle)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("담다(damda)가 도움이 되셨다면 커피 한 잔으로 응원해 주세요.")
                        .font(AppFont.subtext)
                        .foregroundStyle(AppTheme.secondaryText)
                }

                Spacer()

                Button("닫기") {
                    dismiss()
                }
                .font(AppFont.bodyStrong)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(AppTheme.canvasBackground)

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            HStack(alignment: .top, spacing: 14) {
                // Left: KakaoBank QR
                VStack(spacing: 12) {
                    VStack(spacing: 3) {
                        Text("카카오뱅크")
                            .font(AppFont.cardTitle)
                            .foregroundStyle(AppTheme.primaryText)
                        Text("QR 코드 스캔 송금")
                            .font(AppFont.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    Group {
                        if let qrImage = SponAssetLoader.loadImage(name: "kakaobank", ext: "png") {
                            Image(nsImage: qrImage)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                        } else {
                            Image(systemName: "qrcode")
                                .font(.system(size: 72))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    .frame(width: 162, height: 162)
                    .damdaInset(padding: 14, cornerRadius: 12)

                    Text("스마트폰 카메라 또는 카카오뱅크 앱으로 스캔하세요.")
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .damdaCard(padding: 16)

                // Right: PayPal
                VStack(spacing: 12) {
                    VStack(spacing: 3) {
                        Text("PayPal")
                            .font(AppFont.cardTitle)
                            .foregroundStyle(AppTheme.primaryText)
                        Text("PayPal.Me 페이지로 이동")
                            .font(AppFont.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    Button {
                        openURL(paypalURL)
                    } label: {
                        Group {
                            if let paypalImage = SponAssetLoader.loadImage(name: "paypal", ext: "png") {
                                Image(nsImage: paypalImage)
                                    .resizable()
                                    .interpolation(.high)
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 110, height: 110)
                            } else {
                                Image(systemName: "creditcard.fill")
                                    .font(.system(size: 56))
                                    .foregroundStyle(AppTheme.primaryText)
                            }
                        }
                        .frame(width: 162, height: 162)
                        .damdaInset(padding: 14, cornerRadius: 12)
                    }
                    .buttonStyle(.plain)
                    .help("PayPal 후원 페이지 열기")

                    Button {
                        openURL(paypalURL)
                    } label: {
                        Label("PayPal로 후원하기", systemImage: "arrow.up.right.square")
                    }
                    .font(AppFont.bodyStrong)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .damdaCard(padding: 16)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(18)
        }
        .font(AppFont.body)
        .frame(width: 560)
        .background(AppTheme.canvasBackground)
        .preferredColorScheme(.light)
    }
}
