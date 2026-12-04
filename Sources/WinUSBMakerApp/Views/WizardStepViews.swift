import SwiftUI
import UniformTypeIdentifiers
import WinUSBCore

// MARK: - Step 1: ISO 파일 불러오기

struct Step1ISOScreen: View {
    @Bindable var viewModel: MainViewModel
    @Environment(\.openURL) private var openURL
    @State private var isDropTargeted = false

    private let windows11DownloadURL = URL(string: "https://www.microsoft.com/ko-kr/software-download/windows11")!

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 1,
                title: "Windows ISO 파일 불러오기",
                subtitle: "Windows 10/11 공식 ISO 파일을 드래그하거나 선택하세요."
            )

            if viewModel.hasCheckedWimlib && viewModel.wimlibURL == nil {
                wimlibMissingBanner
            }

            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isDropTargeted ? Color.accentColor.opacity(0.06) : AppTheme.insetBackground)
                        .onTapGesture {
                            if !viewModel.isBusy && !viewModel.isInspectingISO && viewModel.selectedISO == nil {
                                viewModel.pickISOFile()
                            }
                        }

                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            isDropTargeted ? Color.accentColor : AppTheme.insetBorder,
                            style: StrokeStyle(
                                lineWidth: isDropTargeted ? 2 : 1.2,
                                dash: viewModel.selectedISO == nil ? [7, 5] : []
                            )
                        )

                    dropZoneContent
                        .padding(22)
                }
                .frame(minHeight: 196)
                .contentShape(Rectangle())
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    guard !viewModel.isBusy && !viewModel.isInspectingISO else { return false }
                    guard let provider = providers.first else { return false }
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        let url: URL?
                        if let data = item as? Data {
                            url = URL(dataRepresentation: data, relativeTo: nil)
                        } else if let nsURL = item as? URL {
                            url = nsURL
                        } else {
                            url = nil
                        }
                        if let url {
                            Task { @MainActor in
                                viewModel.selectISO(url: url)
                            }
                        }
                    }
                    return true
                }

                if let errorMessage = viewModel.isoError {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(AppFont.subtext)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .damdaCard()
        }
    }

    @ViewBuilder
    private var dropZoneContent: some View {
        if viewModel.isInspectingISO {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.regular)
                Text("ISO 이미지를 마운트하여 구조를 검사하는 중...")
                    .font(AppFont.bodyStrong)
                    .foregroundStyle(AppTheme.secondaryText)
            }
        } else if let iso = viewModel.selectedISO {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.green)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(iso.summaryTitle)
                            .font(AppFont.stepTitle)
                            .foregroundStyle(AppTheme.primaryText)
                        Text(iso.fileName)
                            .font(AppFont.subtext)
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer()

                    Text(iso.formattedContentSize)
                        .font(AppFont.bodyStrong.monospacedDigit())
                        .foregroundStyle(AppTheme.primaryText)
                }

                HStack(spacing: 8) {
                    badgeView(text: iso.architecture.displayLabel, color: .blue)
                    if iso.needsWIMSplit {
                        badgeView(text: "4GB 초과 WIM 자동 분할", color: .orange)
                    } else {
                        badgeView(text: iso.isWIM ? "WIM 직접 복사" : "ESD 직접 복사", color: .teal)
                    }
                    if !iso.editions.isEmpty {
                        badgeView(text: "에디션 \(iso.editions.count)개", color: .secondary)
                    }
                }

                Rectangle()
                    .fill(AppTheme.divider)
                    .frame(height: 1)

                HStack(spacing: 8) {
                    Text("UEFI 부팅 이미지 검증 완료")
                        .font(AppFont.subtext)
                        .foregroundStyle(AppTheme.secondaryText)
                    Spacer()
                    Button("다른 ISO 선택...") {
                        viewModel.pickISOFile()
                    }
                    .font(AppFont.captionMedium)
                    .disabled(viewModel.isBusy)

                    Button {
                        openURL(windows11DownloadURL)
                    } label: {
                        Label("ISO 파일 다운로드하기", systemImage: "arrow.up.right.square")
                    }
                    .font(AppFont.captionMedium)
                }
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.doc")
                    .font(.system(size: 38))
                    .foregroundStyle(Color.accentColor.opacity(0.85))

                VStack(spacing: 5) {
                    Text("Windows 10/11 ISO 파일을 여기에 드래그하세요")
                        .font(AppFont.cardTitle)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("UEFI 부트로더와 install.wim/esd 구성을 자동으로 분석합니다.")
                        .font(AppFont.subtext)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    Button("ISO 파일 선택...") {
                        viewModel.pickISOFile()
                    }
                    .font(AppFont.bodyStrong)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        openURL(windows11DownloadURL)
                    } label: {
                        Label("ISO 파일 다운로드하기", systemImage: "arrow.up.right.square")
                    }
                    .font(AppFont.bodyStrong)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .padding(.top, 4)
            }
        }
    }

    private var wimlibMissingBanner: some View {
        let blocksCurrent = viewModel.missingWimlibBlocksCreation
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: blocksCurrent ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(blocksCurrent ? .red : .orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("wimlib-imagex 도구를 찾을 수 없습니다")
                    .font(AppFont.bodyStrong)
                Text(
                    blocksCurrent
                        ? "선택한 ISO의 install.wim이 4GB를 초과하여 wimlib이 반드시 필요합니다. 앱 번들 Helpers 또는 Homebrew(brew install wimlib)를 확인하세요."
                        : "4GB를 초과하는 install.wim 분할 시 wimlib-imagex가 필요합니다. (brew install wimlib 또는 번들 앱 사용)"
                )
                .font(AppFont.caption)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("다시 확인") {
                viewModel.checkWimlib()
            }
            .font(AppFont.captionMedium)
            .controlSize(.regular)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill((blocksCurrent ? Color.red : Color.orange).opacity(0.1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder((blocksCurrent ? Color.red : Color.orange).opacity(0.3), lineWidth: 1)
        )
    }

    private func badgeView(text: String, color: Color) -> some View {
        Text(text)
            .font(AppFont.captionMedium)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Step 2: USB 디스크 선택하기

struct Step2DiskScreen: View {
    @Bindable var viewModel: MainViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 2,
                title: "대상 USB 디스크 선택하기",
                subtitle: "Windows 설치 파일을 담을 외장 USB 드라이브를 선택하세요."
            )

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("연결된 외장 드라이브", systemImage: "externaldrive.connected.to.line.below")
                        .font(AppFont.cardTitle)
                    Spacer()
                    Button {
                        Task { await viewModel.refreshDisks() }
                    } label: {
                        if viewModel.isLoadingDisks {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("새로고침", systemImage: "arrow.clockwise")
                                .font(AppFont.captionMedium)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .disabled(viewModel.isBusy || viewModel.isLoadingDisks)
                }

                if viewModel.availableDisks.isEmpty {
                    HStack(spacing: 12) {
                        Image(systemName: "externaldrive.badge.questionmark")
                            .font(.title2)
                            .foregroundStyle(AppTheme.secondaryText)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("연결된 이동식 USB 드라이브가 없습니다.")
                                .font(AppFont.bodyStrong)
                                .foregroundStyle(AppTheme.primaryText)
                            Text("8GB 이상의 USB 메모리를 연결하면 자동으로 목록에 나타납니다.")
                                .font(AppFont.subtext)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        Spacer()
                    }
                    .damdaInset(padding: 16, cornerRadius: 10)
                } else {
                    VStack(spacing: 8) {
                        ForEach(viewModel.availableDisks) { disk in
                            diskChoiceRow(disk)
                        }
                    }
                }

                if let selectedDisk = viewModel.selectedDisk {
                    if !selectedDisk.isRecommendedSize {
                        Label("최소 8GB 이상의 USB 드라이브 사용을 권장합니다.", systemImage: "exclamationmark.triangle.fill")
                            .font(AppFont.subtext)
                            .foregroundStyle(.orange)
                    }
                    if !viewModel.isDiskCapacitySufficient, let iso = viewModel.selectedISO {
                        Label("선택한 USB 용량(\(selectedDisk.formattedSize))이 ISO 내용(\(iso.formattedContentSize))보다 작습니다.", systemImage: "xmark.octagon.fill")
                            .font(AppFont.subtext)
                            .foregroundStyle(.red)
                    }
                }

                Rectangle()
                    .fill(AppTheme.divider)
                    .frame(height: 1)

                Toggle("외장 SSD/HDD 포함 (고급)", isOn: $viewModel.includeNonRemovableExternal)
                    .font(AppFont.subtext)
                    .disabled(viewModel.isBusy)

                if viewModel.includeNonRemovableExternal {
                    Label("외장 SSD/HDD가 목록에 표시됩니다. 백업 드라이브를 잘못 선택하면 모든 데이터가 삭제되니 주의하세요.", systemImage: "exclamationmark.shield.fill")
                        .font(AppFont.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let diskError = viewModel.diskError {
                    Label(diskError, systemImage: "exclamationmark.triangle.fill")
                        .font(AppFont.subtext)
                        .foregroundStyle(.red)
                }
            }
            .damdaCard()
        }
    }

    private func diskChoiceRow(_ disk: DiskInfo) -> some View {
        let isSelected = viewModel.selectedDiskID == disk.bsdName
        return Button {
            viewModel.selectedDiskID = disk.bsdName
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : AppTheme.secondaryText.opacity(0.6))

                Image(systemName: disk.isExternalSSDLike ? "externaldrive.fill" : "mediastick")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : AppTheme.secondaryText)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(disk.displayName)
                        .font(AppFont.bodyStrong)
                        .foregroundStyle(AppTheme.primaryText)
                    HStack(spacing: 6) {
                        Text(disk.devicePath)
                            .font(AppFont.monoCaption)
                        Text("·")
                        Text(disk.busProtocol)
                        if !disk.mountedVolumeNames.isEmpty {
                            Text("·")
                            Text(disk.mountedVolumeNames.joined(separator: ", "))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .font(AppFont.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                }

                Spacer()

                Text(disk.formattedSize)
                    .font(AppFont.bodyStrong.monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.06) : AppTheme.insetBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : AppTheme.insetBorder,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isBusy)
    }
}

// MARK: - Step 3: Windows 11 우회설치 설정

struct Step3BypassScreen: View {
    @Bindable var viewModel: MainViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 3,
                title: "Windows 11 우회설치 설정",
                subtitle: "필요한 우회 항목을 선택하세요. 선택하지 않으면 순정 설치 USB로 생성됩니다."
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("설치 편의 및 요구사항 우회", systemImage: "wand.and.stars")
                        .font(AppFont.cardTitle)
                    Spacer()
                    if viewModel.options.windows11Bypass.isEnabled {
                        Text("\(viewModel.options.windows11Bypass.activeSummaryTags.count)개 선택됨")
                            .font(AppFont.captionMedium)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }

                bypassOptionRow(
                    isOn: $viewModel.options.windows11Bypass.bypassSystemRequirements,
                    title: "TPM 2.0 · 보안 부팅 · RAM(4GB) 요구사항 우회",
                    subtitle: "LabConfig 레지스트리를 적용해 구형 PC 및 가상머신에서도 Windows 11 설치를 허용합니다."
                )

                bypassOptionRow(
                    isOn: $viewModel.options.windows11Bypass.bypassMicrosoftAccount,
                    title: "Microsoft 계정 로그인 우회 (로컬 계정 허용)",
                    subtitle: "BypassNRO 및 OOBE 온라인 계정·Wi-Fi 화면을 건너뛰어 오프라인 로컬 계정을 만들 수 있습니다."
                )

                bypassOptionRow(
                    isOn: $viewModel.options.windows11Bypass.skipPrivacyQuestions,
                    title: "초기 개인정보 동의 질문 건너뛰기",
                    subtitle: "설치 직후 개인정보 설정 질문 화면을 자동으로 최소화합니다."
                )
            }
            .disabled(viewModel.isBusy)
            .damdaCard()

            HStack(spacing: 10) {
                Image(systemName: viewModel.options.windows11Bypass.isEnabled ? "doc.badge.gearshape.fill" : "checkmark.shield")
                    .foregroundStyle(viewModel.options.windows11Bypass.isEnabled ? Color.accentColor : AppTheme.secondaryText)
                Text(
                    viewModel.options.windows11Bypass.isEnabled
                        ? "USB 루트에 autounattend.xml이 자동 생성됩니다 (원본 WIM 파일 무변조)."
                        : "모든 우회 항목이 꺼져 있습니다. Microsoft 순정 상태 그대로 설치 USB를 만듭니다."
                )
                .font(AppFont.subtext)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .damdaCard(padding: 13)
        }
    }

    private func bypassOptionRow(
        isOn: Binding<Bool>,
        title: String,
        subtitle: String
    ) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(AppFont.bodyStrong)
                    .foregroundStyle(AppTheme.primaryText)
                Text(subtitle)
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 6)
        }
        .toggleStyle(.checkbox)
        .frame(maxWidth: .infinity, alignment: .leading)
        .damdaInset(padding: 13, cornerRadius: 10)
    }
}

// MARK: - Step 4: USB 디스크 이름 입력 및 시작

struct Step4ReviewScreen: View {
    @Bindable var viewModel: MainViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 4,
                title: "USB 디스크 이름 입력 및 시작",
                subtitle: "새로 포맷될 USB 드라이브의 이름과 최종 구성을 확인하세요."
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("USB 볼륨 이름 (FAT32)", systemImage: "tag")
                        .font(AppFont.cardTitle)
                    Spacer()
                    Text("\(viewModel.options.volumeLabel.count)/11")
                        .font(AppFont.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                }

                TextField("WININSTALL", text: Binding(
                    get: { viewModel.options.volumeLabel },
                    set: { viewModel.options.volumeLabel = CreationOptions.sanitizeFAT32Label($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .font(AppFont.monoBody)
                .disabled(viewModel.isBusy)

                if let labelError = viewModel.labelValidationError {
                    Text(labelError)
                        .font(AppFont.subtext)
                        .foregroundStyle(.red)
                } else {
                    Text("영문 대문자, 숫자, '-', '_' 조합으로 최대 11자까지 입력할 수 있습니다.")
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .damdaCard()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("생성 요약", systemImage: "list.bullet.rectangle")
                        .font(AppFont.cardTitle)
                    Spacer()
                    Button("고급 설정") {
                        viewModel.showAdvancedSettingsSheet = true
                    }
                    .font(AppFont.captionMedium)
                    .controlSize(.regular)
                }

                VStack(spacing: 8) {
                    summaryRow(
                        label: "Windows ISO",
                        value: viewModel.selectedISO.map { "\($0.summaryTitle) · \($0.formattedContentSize)" } ?? "-"
                    )
                    summaryRow(
                        label: "대상 USB",
                        value: viewModel.selectedDisk.map { "\($0.displayName) (\($0.bsdName), \($0.formattedSize))" } ?? "-"
                    )
                    summaryRow(
                        label: "파티션 / WIM 분할",
                        value: "\(viewModel.options.partitionScheme.diskutilArgument) (FAT32) · " + ((viewModel.selectedISO?.needsWIMSplit ?? false) ? "\(viewModel.options.wimSplitSizeMB) MiB 분할" : "직접 복사")
                    )
                    summaryRow(
                        label: "Windows 11 우회",
                        value: viewModel.options.windows11Bypass.isEnabled
                            ? viewModel.options.windows11Bypass.activeSummaryTags.joined(separator: ", ")
                            : "적용 안 함 (순정 설치)"
                    )
                }
            }
            .damdaCard()

            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("시작 시 선택한 USB 드라이브의 기존 데이터와 파티션이 모두 삭제되고 FAT32로 초기화됩니다.")
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.orange.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
            )
        }
    }

    private func summaryRow(label: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(AppFont.subtext)
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 138, alignment: .leading)
            Text(value)
                .font(AppFont.bodyStrong)
                .foregroundStyle(AppTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .damdaInset(padding: 10, cornerRadius: 8)
    }
}

// MARK: - Step 5: 부팅 디스크 만드는 과정 보여주기 (진행 바 굵게)

struct Step5ProgressScreen: View {
    @Bindable var viewModel: MainViewModel

    private var currentProgress: CreationProgress {
        viewModel.progress ?? CreationProgress(
            stage: .preparing,
            overallFraction: 0,
            stageFraction: 0,
            bytesWritten: 0,
            totalBytes: max(viewModel.selectedISO?.totalContentSize ?? 1, 1),
            detailMessage: "작업을 준비하고 있습니다..."
        )
    }

    private var visibleStages: [CreationStage] {
        if viewModel.selectedISO?.needsWIMSplit == true {
            return [.preparing, .mountingISO, .formattingDisk, .copyingFiles, .splittingWIM, .finalizing]
        }
        return [.preparing, .mountingISO, .formattingDisk, .copyingFiles, .finalizing]
    }

    var body: some View {
        let progress = currentProgress
        let hasError = viewModel.lastError != nil
        let isCompleted = viewModel.isCompleted

        VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 5,
                title: isCompleted ? "설치 디스크 생성 완료" : (hasError ? "작업 중단됨" : "Windows 부팅 디스크 생성 중"),
                subtitle: isCompleted
                    ? "이제 USB를 안전하게 추출한 뒤 PC에 연결해 UEFI로 부팅할 수 있습니다."
                    : (hasError ? "작업 중 문제가 발생했습니다. 아래 내용을 확인하세요." : "잠시만 기다려 주세요. 작업이 끝날 때까지 USB를 분리하지 마세요.")
            )

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    if isCompleted {
                        Label("완료되었습니다", systemImage: "checkmark.circle.fill")
                            .font(AppFont.cardTitle)
                            .foregroundStyle(.green)
                    } else if hasError {
                        Label("오류 또는 취소됨", systemImage: "exclamationmark.triangle.fill")
                            .font(AppFont.cardTitle)
                            .foregroundStyle(.red)
                    } else {
                        Label(progress.stage.title, systemImage: "gearshape.2.fill")
                            .font(AppFont.cardTitle)
                            .foregroundStyle(AppTheme.primaryText)
                    }

                    Spacer()

                    Text("\(Int((progress.overallFraction * 100).rounded()))%")
                        .font(AppFont.progressPercent.monospacedDigit())
                        .foregroundStyle(isCompleted ? .green : (hasError ? .red : Color.accentColor))
                }

                // Thick 18pt capsule progress bar
                ThickProgressBar(
                    fraction: progress.overallFraction,
                    tint: isCompleted ? .green : (hasError ? .red : .accentColor)
                )

                Text(viewModel.lastError ?? viewModel.statusMessage ?? progress.detailMessage)
                    .font(AppFont.subtext)
                    .foregroundStyle(hasError ? .red : AppTheme.secondaryText)
                    .lineLimit(2, reservesSpace: true)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack {
                    if progress.totalBytes > 0 {
                        let writtenStr = ByteCountFormatter.string(fromByteCount: Int64(clamping: progress.bytesWritten), countStyle: .file)
                        let totalStr = ByteCountFormatter.string(fromByteCount: Int64(clamping: progress.totalBytes), countStyle: .file)
                        Text("\(writtenStr) / \(totalStr)")
                    }
                    Spacer()
                    if viewModel.isCreating {
                        if let speed = progress.bytesPerSecond, speed > 0 {
                            Text(formatSpeed(speed))
                        }
                        if let eta = progress.estimatedSecondsRemaining, eta > 1 {
                            Text("· 약 \(formatDuration(eta)) 남음")
                        }
                    }
                }
                .font(AppFont.subtext.monospacedDigit())
                .foregroundStyle(AppTheme.secondaryText)
            }
            .damdaCard()

            VStack(alignment: .leading, spacing: 8) {
                Text("진행 단계")
                    .font(AppFont.cardTitle)
                    .foregroundStyle(AppTheme.primaryText)

                ForEach(visibleStages, id: \.rawValue) { stage in
                    stageChecklistRow(stage: stage, current: progress.stage, isCompleted: isCompleted, hasError: hasError)
                }
            }
            .damdaCard()
        }
    }

    private func stageChecklistRow(
        stage: CreationStage,
        current: CreationStage,
        isCompleted: Bool,
        hasError: Bool
    ) -> some View {
        let state: StageState = {
            if isCompleted || current.rawValue > stage.rawValue {
                return .done
            }
            if current == stage {
                return hasError ? .failed : .active
            }
            return .pending
        }()

        return HStack(spacing: 10) {
            Group {
                switch state {
                case .done:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .active:
                    ProgressView()
                        .controlSize(.small)
                case .failed:
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.red)
                case .pending:
                    Image(systemName: "circle")
                        .foregroundStyle(AppTheme.secondaryText.opacity(0.45))
                }
            }
            .frame(width: 20, height: 20)

            Text(stage.title)
                .font(state == .active ? AppFont.bodyStrong : AppFont.body)
                .foregroundStyle(state == .pending ? AppTheme.secondaryText : AppTheme.primaryText)

            Spacer()

            if state == .done {
                Text("완료")
                    .font(AppFont.captionMedium)
                    .foregroundStyle(.green)
            } else if state == .active {
                Text("진행 중")
                    .font(AppFont.captionMedium)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .damdaInset(padding: 11, cornerRadius: 9)
    }

    private enum StageState {
        case done, active, failed, pending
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

struct ThickProgressBar: View {
    let fraction: Double
    var tint: Color = .accentColor

    var body: some View {
        let clamped = min(max(fraction, 0), 1)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppTheme.divider)

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.85), tint],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: clamped > 0 ? max(18, geo.size.width * clamped) : 0)
                    .animation(.easeInOut(duration: 0.2), value: clamped)
            }
        }
        .frame(height: 18)
    }
}

private func stepHeader(stepNumber: Int, title: String, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text("STEP \(stepNumber)")
            .font(AppFont.stepBadge)
            .foregroundStyle(Color.accentColor)
        Text(title)
            .font(AppFont.stepTitle)
            .foregroundStyle(AppTheme.primaryText)
        Text(subtitle)
            .font(AppFont.subtext)
            .foregroundStyle(AppTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}
