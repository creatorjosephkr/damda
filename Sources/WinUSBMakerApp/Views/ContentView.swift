import SwiftUI
import WinUSBCore

struct ContentView: View {
    @Bindable var viewModel: MainViewModel
    @State private var headerHeight: CGFloat = 0
    @State private var bodyContentHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    @State private var showCancelAllConfirmation = false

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
        .frame(minWidth: 680, idealWidth: 760, minHeight: 380)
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
        .sheet(isPresented: $viewModel.showUpdateSheet) {
            if let release = viewModel.availableUpdate {
                UpdateAvailableSheetView(
                    release: release,
                    currentVersion: GitHubUpdateChecker.currentAppVersion(),
                    onDismiss: { viewModel.showUpdateSheet = false }
                )
            }
        }
        .alert("업데이트 확인", isPresented: $viewModel.showUpdateCheckAlert) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(viewModel.updateCheckMessage ?? "")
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

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("종료", systemImage: "power")
                        .font(AppFont.captionMedium)
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, 4)
                }
                .help("앱 종료 (⌘Q)")
            }
        }
        .alert("USB 드라이브의 모든 데이터가 삭제됩니다", isPresented: $viewModel.showEraseConfirmation) {
            Button("취소", role: .cancel) {}
            Button("포맷 및 생성 시작", role: .destructive) {
                viewModel.confirmAndStartCreation()
            }
        } message: {
            if !viewModel.selectedDisks.isEmpty {
                let bypassSummary = viewModel.options.windows11Bypass.isEnabled
                    ? "\n• Windows 11 우회: \(viewModel.options.windows11Bypass.activeSummaryTags.joined(separator: ", "))"
                    : ""
                if viewModel.selectedDisks.count == 1, let disk = viewModel.selectedDisk {
                    let volumes = disk.mountedVolumeNames.isEmpty
                        ? "없음"
                        : disk.mountedVolumeNames.joined(separator: ", ")
                    Text(
                        """
                        선택한 드라이브를 FAT32(\(viewModel.options.partitionScheme.diskutilArgument))로 완전히 포맷합니다.

                        • 장치: \(viewModel.diskTitleWithPortLabel(disk)) (\(disk.devicePath))
                        • 용량: \(disk.formattedSize)
                        • 볼륨 이름: \(viewModel.options.volumeLabel)
                        • 현재 볼륨: \(volumes)\(bypassSummary)

                        이 작업은 되돌릴 수 없습니다. 계속하시겠습니까?
                        """
                    )
                } else {
                    let diskList = viewModel.selectedDisks
                        .map { "• \(viewModel.diskTitleWithPortLabel($0)) (\($0.devicePath), \($0.formattedSize))" }
                        .joined(separator: "\n")
                    Text(
                        """
                        선택한 \(viewModel.selectedDisks.count)개 드라이브를 FAT32(\(viewModel.options.partitionScheme.diskutilArgument))로 동시에 포맷합니다.

                        \(diskList)
                        • 볼륨 이름: \(viewModel.options.volumeLabel)\(bypassSummary)

                        이 작업은 되돌릴 수 없습니다. 계속하시겠습니까?
                        """
                    )
                }
            }
        }
        .alert("진행 중인 작업을 모두 취소할까요?", isPresented: $showCancelAllConfirmation) {
            Button("계속 진행", role: .cancel) {}
            Button("전체 취소하기", role: .destructive) {
                viewModel.cancelCreation()
            }
        } message: {
            Text("진행 중인 모든 USB 제작 작업을 중단하고 임시 ISO 마운트를 정리합니다.")
        }
        .alert("이 USB 제작을 취소할까요?", isPresented: $viewModel.showCancelJobConfirmation) {
            Button("계속 진행", role: .cancel) {
                viewModel.pendingCancelJob = nil
            }
            Button("취소하기", role: .destructive) {
                viewModel.confirmCancelDiskJob()
            }
        } message: {
            if let job = viewModel.pendingCancelJob {
                Text(
                    """
                    \(viewModel.diskTitleWithPortLabel(job.disk)) (\(job.disk.bsdName)) 제작 작업을 중단합니다.
                    다른 진행 중인 USB 작업은 그대로 계속됩니다.
                    """
                )
            }
        }
        .alert("새로운 USB 디스크가 감지되었습니다", isPresented: $viewModel.showNewDiskConfirmation) {
            Button("건너뛰기", role: .cancel) {
                viewModel.skipPendingNewDisk()
            }
            Button("제작 시작", role: .destructive) {
                viewModel.confirmPendingNewDisk()
            }
        } message: {
            if let disk = viewModel.currentPendingNewDisk {
                let volumes = disk.mountedVolumeNames.isEmpty
                    ? "없음"
                    : disk.mountedVolumeNames.joined(separator: ", ")
                Text(
                    """
                    이 디스크로 Windows 설치 USB 제작을 바로 진행할까요? 기존 데이터는 모두 삭제됩니다.

                    • 장치: \(viewModel.diskTitleWithPortLabel(disk)) (\(disk.devicePath))
                    • 용량: \(disk.formattedSize)
                    • 현재 볼륨: \(volumes)
                    """
                )
            }
        }
    }

    // MARK: - Header

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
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
                Text("Windows 설치 USB 만들기 · 다중 USB 동시 제작 지원")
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
                    Text(
                        viewModel.hasAnyCompletedDisk
                            ? "완료된 USB는 위 목록에서 바로 안전 추출할 수 있습니다."
                            : "작업 중에는 USB를 분리하지 마세요."
                    )
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.secondaryText)
                    Spacer()
                    Button("취소", role: .cancel) {
                        showCancelAllConfirmation = true
                    }
                    .font(AppFont.bodyStrong)
                    .controlSize(.large)
                }
            } else if viewModel.isCompleted {
                let isMulti = viewModel.isMultiDiskMode
                let isEjected = isMulti ? viewModel.allCompletedDisksEjected : viewModel.didEjectCompletedDisk
                let isEjecting = isMulti ? viewModel.diskJobs.contains(where: { $0.isEjecting }) : viewModel.isEjectingCompletedDisk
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
                        if isEjected {
                            Label(isMulti ? "모두 추출 완료" : "USB 추출 완료", systemImage: "checkmark.circle.fill")
                        } else {
                            Label(isMulti ? "모두 안전 추출" : "USB 안전 추출", systemImage: "eject.fill")
                        }
                    }
                    .font(AppFont.bodyStrong)
                    .buttonStyle(.borderedProminent)
                    .tint(isEjected ? Color(red: 0.62, green: 0.65, blue: 0.70) : .accentColor)
                    .controlSize(.large)
                    .disabled(isEjected || isEjecting)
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
