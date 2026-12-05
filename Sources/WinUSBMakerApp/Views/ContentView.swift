import SwiftUI
import WinUSBCore

struct ContentView: View {
    @Bindable var viewModel: MainViewModel
    @State private var headerHeight: CGFloat = 0
    @State private var bodyContentHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0

    private var desiredContentHeight: CGFloat {
        guard headerHeight > 0, bodyContentHeight > 0, footerHeight > 0 else { return 0 }
        return headerHeight + bodyContentHeight + footerHeight + 2
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                headerView
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
                    .padding(.bottom, 10)

                Rectangle()
                    .fill(AppTheme.divider)
                    .frame(height: 1)

                WizardStepBarView(
                    currentStep: viewModel.currentStep,
                    isLocked: viewModel.isBusy,
                    onSelectStep: { viewModel.jumpToStep($0) }
                )
            }
            .background(AppTheme.canvasBackground)
            .measureHeight { headerHeight = $0 }

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            ScrollView {
                Group {
                    switch viewModel.currentStep {
                    case .selectISO:
                        Step1ISOScreen(viewModel: viewModel)
                    case .selectDisk:
                        Step2DiskScreen(viewModel: viewModel)
                    case .bypassOptions:
                        Step3BypassScreen(viewModel: viewModel)
                    case .reviewAndStart:
                        Step4ReviewScreen(viewModel: viewModel)
                    case .creating:
                        Step5ProgressScreen(viewModel: viewModel)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .measureHeight { bodyContentHeight = $0 }
            }

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            footerView
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(AppTheme.canvasBackground)
                .measureHeight { footerHeight = $0 }
        }
        .font(AppFont.body)
        .frame(minWidth: 580, idealWidth: 640, minHeight: 360)
        .background(AppTheme.canvasBackground)
        .background(WindowHeightSync(desiredContentHeight: desiredContentHeight))
        .sheet(isPresented: $viewModel.showDiskManageSheet) {
            DiskManageSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showAdvancedSettingsSheet) {
            AdvancedSettingsSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showSponsorSheet) {
            SponsorSheetView()
        }
        .sheet(isPresented: $viewModel.showPrivacyPolicySheet) {
            PrivacyPolicySheetView()
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.showPrivacyPolicySheet = true
                } label: {
                    Text("개인정보처리방침")
                        .font(AppFont.captionMedium)
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, 4)
                }
                .help("개인정보처리방침 안내")

                Button {
                    viewModel.showSponsorSheet = true
                } label: {
                    SponIconView(size: 18)
                        .foregroundStyle(AppTheme.primaryText.opacity(0.8))
                        .padding(4)
                }
                .help("개발자 후원하기")
            }
        }
        .alert("USB 드라이브의 모든 데이터가 삭제됩니다", isPresented: $viewModel.showEraseConfirmation) {
            Button("취소", role: .cancel) {}
            Button("포맷 및 생성 시작", role: .destructive) {
                viewModel.confirmAndStartCreation()
            }
        } message: {
            if let disk = viewModel.selectedDisk {
                let volumes = disk.mountedVolumeNames.isEmpty
                    ? "없음"
                    : disk.mountedVolumeNames.joined(separator: ", ")
                let bypassSummary = viewModel.options.windows11Bypass.isEnabled
                    ? "\n• Windows 11 우회: \(viewModel.options.windows11Bypass.activeSummaryTags.joined(separator: ", "))"
                    : ""
                Text(
                    """
                    선택한 드라이브를 FAT32(\(viewModel.options.partitionScheme.diskutilArgument))로 완전히 포맷합니다.

                    • 장치: \(disk.displayName) (\(disk.devicePath))
                    • 용량: \(disk.formattedSize)
                    • 볼륨 이름: \(viewModel.options.volumeLabel)
                    • 현재 볼륨: \(volumes)\(bypassSummary)

                    이 작업은 되돌릴 수 없습니다. 계속하시겠습니까?
                    """
                )
            }
        }
    }

    // MARK: - Header

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var headerView: some View {
        HStack(spacing: 12) {
            AppIconView(size: 46)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text("담다")
                        .font(AppFont.appTitle)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("damda v\(appVersion)")
                        .font(AppFont.captionMedium)
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(AppTheme.chipBackground, in: Capsule())
                }
                Text("Windows 설치 USB 만들기")
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    viewModel.showDiskManageSheet = true
                } label: {
                    Label("파티션 · 포맷", systemImage: "rectangle.split.3x1")
                }
                .font(AppFont.captionMedium)
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(viewModel.isBusy)

                Button {
                    viewModel.showAdvancedSettingsSheet = true
                } label: {
                    Label("고급 설정", systemImage: "gearshape")
                }
                .font(AppFont.captionMedium)
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(viewModel.isBusy)
            }
        }
    }

    // MARK: - Footer

    @ViewBuilder
    private var footerView: some View {
        switch viewModel.currentStep {
        case .selectISO:
            HStack {
                Text(viewModel.selectedISO.map { "\($0.summaryTitle) 선택됨" } ?? "먼저 Windows ISO 파일을 불러오세요.")
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Button {
                    viewModel.goToNextStep()
                } label: {
                    Label("다음", systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon)
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!viewModel.canAdvanceFromStep1)
            }

        case .selectDisk:
            HStack {
                Button {
                    viewModel.goToPreviousStep()
                } label: {
                    Label("이전", systemImage: "chevron.left")
                }
                .font(AppFont.bodyStrong)
                .controlSize(.large)
                .disabled(viewModel.isBusy)

                Spacer()

                Button {
                    viewModel.goToNextStep()
                } label: {
                    Label("다음", systemImage: "chevron.right")
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!viewModel.canAdvanceFromStep2)
            }

        case .bypassOptions:
            HStack {
                Button {
                    viewModel.goToPreviousStep()
                } label: {
                    Label("이전", systemImage: "chevron.left")
                }
                .font(AppFont.bodyStrong)
                .controlSize(.large)
                .disabled(viewModel.isBusy)

                Spacer()

                Button {
                    viewModel.goToNextStep()
                } label: {
                    Label(
                        viewModel.options.windows11Bypass.isEnabled ? "다음" : "건너뛰고 다음",
                        systemImage: "chevron.right"
                    )
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(viewModel.isBusy)
            }

        case .reviewAndStart:
            HStack {
                Button {
                    viewModel.goToPreviousStep()
                } label: {
                    Label("이전", systemImage: "chevron.left")
                }
                .font(AppFont.bodyStrong)
                .controlSize(.large)
                .disabled(viewModel.isBusy)

                Spacer()

                Button {
                    viewModel.requestStartCreation()
                } label: {
                    Label("설치 디스크 만들기 시작", systemImage: "bolt.fill")
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!viewModel.canStartCreation)
            }

        case .creating:
            if viewModel.isCreating {
                HStack {
                    Text("작업 중에는 USB를 분리하지 마세요.")
                        .font(AppFont.subtext)
                        .foregroundStyle(AppTheme.secondaryText)
                    Spacer()
                    Button("취소", role: .cancel) {
                        viewModel.cancelCreation()
                    }
                    .font(AppFont.bodyStrong)
                    .controlSize(.large)
                }
            } else if viewModel.isCompleted {
                HStack {
                    Button {
                        viewModel.resetWizardToStart()
                    } label: {
                        Label("처음으로", systemImage: "arrow.counterclockwise")
                    }
                    .font(AppFont.bodyStrong)
                    .controlSize(.large)

                    Spacer()

                    Button {
                        viewModel.ejectCompletedDisk()
                    } label: {
                        if viewModel.didEjectCompletedDisk {
                            Label("USB 추출 완료", systemImage: "checkmark.circle.fill")
                        } else {
                            Label("USB 안전 추출", systemImage: "eject.fill")
                        }
                    }
                    .font(AppFont.bodyStrong)
                    .buttonStyle(.borderedProminent)
                    .tint(viewModel.didEjectCompletedDisk ? Color(red: 0.62, green: 0.65, blue: 0.70) : .accentColor)
                    .controlSize(.large)
                    .disabled(viewModel.didEjectCompletedDisk || viewModel.isEjectingCompletedDisk)
                }
            } else {
                HStack {
                    Button {
                        viewModel.returnToReviewStep()
                    } label: {
                        Label("이전 단계로", systemImage: "chevron.left")
                    }
                    .font(AppFont.bodyStrong)
                    .controlSize(.large)

                    Spacer()

                    Button {
                        viewModel.requestStartCreation()
                    } label: {
                        Label("다시 시도", systemImage: "arrow.clockwise")
                    }
                    .font(AppFont.bodyStrong)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!viewModel.canStartCreation)
                }
            }
        }
    }
}
