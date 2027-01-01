import SwiftUI
import UniformTypeIdentifiers
import WinUSBCore

// MARK: - Step 1: ISO 파일 불러오기

struct Step1ISOScreen: View {
    @Bindable var viewModel: MainViewModel
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 1,
                title: "Windows ISO 파일 불러오기",
                subtitle: "Windows 10/11 공식 ISO 파일을 드래그하거나 선택하세요. 2개 이상의 USB를 동시에 제작할 수 있습니다."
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
                        viewModel.openISODownloadWindow()
                    } label: {
                        Label("ISO 파일 다운로드하기", systemImage: "arrow.down.circle")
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
                        viewModel.openISODownloadWindow()
                    } label: {
                        Label("ISO 파일 다운로드하기", systemImage: "arrow.down.circle")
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
                subtitle: "Windows 설치 파일을 담을 외장 USB 드라이브를 선택하세요. 여러 개를 선택하면 동시에 제작합니다."
            )

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("연결된 외장 드라이브", systemImage: "externaldrive.connected.to.line.below")
                        .font(AppFont.cardTitle)
                    if !viewModel.selectedDisks.isEmpty {
                        Text("\(viewModel.selectedDisks.count)개 선택됨")
                            .font(AppFont.captionMedium)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                    Spacer()
                    if viewModel.availableDisks.count >= 2 {
                        let allSelected = viewModel.selectedDiskIDs.count == viewModel.availableDisks.count
                        Button(allSelected ? "선택 해제" : "전체 선택") {
                            if allSelected {
                                viewModel.clearDiskSelection()
                            } else {
                                viewModel.selectAllDisks()
                            }
                        }
                        .font(AppFont.captionMedium)
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .disabled(viewModel.isBusy)
                    }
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

                if viewModel.selectedDisks.contains(where: { !$0.isRecommendedSize }) {
                    Label("최소 8GB 이상의 USB 드라이브 사용을 권장합니다.", systemImage: "exclamationmark.triangle.fill")
                        .font(AppFont.subtext)
                        .foregroundStyle(.orange)
                }
                if let iso = viewModel.selectedISO {
                    let insufficient = viewModel.selectedDisks.filter { !viewModel.isCapacitySufficient(for: $0) }
                    if !insufficient.isEmpty {
                        let names = insufficient.map { "\($0.displayName)(\($0.formattedSize))" }.joined(separator: ", ")
                        Label("선택한 USB 용량이 ISO 내용(\(iso.formattedContentSize))보다 작습니다: \(names)", systemImage: "xmark.octagon.fill")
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
        let isSelected = viewModel.selectedDiskIDs.contains(disk.bsdName)
        let isEjecting = viewModel.ejectingDiskIDs.contains(disk.bsdName)
        return HStack(spacing: 10) {
            Button {
                viewModel.toggleDiskSelection(disk.bsdName)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : AppTheme.secondaryText.opacity(0.6))

                    Image(systemName: disk.isExternalSSDLike ? "externaldrive.fill" : "mediastick")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : AppTheme.secondaryText)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(disk.displayName)
                                .font(AppFont.bodyStrong)
                                .foregroundStyle(AppTheme.primaryText)
                            USBPortLabelButton(viewModel: viewModel, disk: disk)
                        }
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
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isBusy || isEjecting)

            Button {
                viewModel.ejectDiskFromSelection(disk)
            } label: {
                if isEjecting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "eject.fill")
                        .font(.caption)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("안전 추출")
            .disabled(viewModel.isBusy || isEjecting)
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
                        value: viewModel.selectedDisks.isEmpty
                            ? "-"
                            : viewModel.selectedDisks.map { "\(viewModel.diskTitleWithPortLabel($0)) (\($0.bsdName), \($0.formattedSize))" }.joined(separator: "\n")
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
                Text(
                    viewModel.selectedDisks.count > 1
                        ? "시작 시 선택한 \(viewModel.selectedDisks.count)개 USB 드라이브의 기존 데이터와 파티션이 모두 삭제되고 FAT32로 초기화됩니다."
                        : "시작 시 선택한 USB 드라이브의 기존 데이터와 파티션이 모두 삭제되고 FAT32로 초기화됩니다."
                )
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
    @State private var expandedCompletedJobIDs: Set<String> = []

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
        let overall = viewModel.overallProgressFraction
        let buildableJobs = viewModel.diskJobs.filter { !$0.isInsufficientCapacity }
        let totalCount = buildableJobs.count
        let doneCount = buildableJobs.filter { $0.isCompleted }.count
        let isAllDone = !viewModel.isCreating && totalCount > 0 && doneCount == totalCount
        let hasAnyError = buildableJobs.contains { $0.hasError }

        VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 5,
                title: isAllDone
                    ? "설치 디스크 생성 완료"
                    : (viewModel.isCreating
                        ? (viewModel.isMultiDiskMode ? "Windows 부팅 디스크 동시 생성 중" : "Windows 부팅 디스크 생성 중")
                        : "작업 종료"),
                subtitle: viewModel.isCreating
                    ? "다른 USB를 추가로 연결하면 2개 이상 동시에 제작할 수 있으며, 완료된 USB는 바로 안전 추출할 수 있습니다."
                    : (hasAnyError ? "일부 또는 전체 작업이 중단되었습니다. 각 디스크 상태를 확인하세요." : "모든 USB를 안전하게 추출한 뒤 분리하세요.")
            )

            HStack(alignment: .top, spacing: 14) {
                // Left column: overall progress, hot-plug check option, boot menu guide
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Label("전체 진행률", systemImage: isAllDone ? "checkmark.circle.fill" : "externaldrive.fill.badge.plus")
                                .font(AppFont.cardTitle)
                                .foregroundStyle(isAllDone ? .green : AppTheme.primaryText)
                            Spacer()
                            Text("\(Int((overall * 100).rounded()))%")
                                .font(AppFont.progressPercent.monospacedDigit())
                                .foregroundStyle(isAllDone ? .green : .orange)
                        }

                        ThickProgressBar(
                            fraction: overall,
                            tint: isAllDone ? .green : .orange
                        )

                        Text("\(doneCount) / \(totalCount) 완료")
                            .font(AppFont.subtext.monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .damdaCard()

                    if viewModel.isCreating {
                        autoStartNewUSBBanner
                    }

                    if let notice = viewModel.hotPlugNotice {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(notice)
                                .font(AppFont.caption)
                                .foregroundStyle(AppTheme.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.orange.opacity(0.09))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
                        )
                    }

                    if viewModel.hasAnyCompletedDisk || viewModel.isCompleted {
                        uefiBootTipBanner
                    }
                }
                .frame(width: 248)

                // Right column: individual USB disk creation cards
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(viewModel.diskJobs) { job in
                        diskJobCard(job)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private var autoStartNewUSBBanner: some View {
        Toggle(isOn: $viewModel.autoStartNewUSBs) {
            VStack(alignment: .leading, spacing: 2) {
                Text("새 USB 연결 시 제작 여부 확인")
                    .font(AppFont.bodyStrong)
                    .foregroundStyle(AppTheme.primaryText)
                Text("제작 중 새로 연결된 이동식 USB를 감지하면 디스크 내용과 상관없이 제작 여부를 묻고 진행합니다. (외장 SSD/HDD 제외)")
                    .font(AppFont.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 6)
        }
        .toggleStyle(.checkbox)
        .frame(maxWidth: .infinity, alignment: .leading)
        .damdaCard(padding: 13)
    }

    private var uefiBootTipBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.blue)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text("PC 부팅 메뉴 안내")
                    .font(AppFont.bodyStrong)
                    .foregroundStyle(AppTheme.primaryText)
                Text(
                    viewModel.options.partitionScheme == .gpt
                        ? "BIOS/UEFI 부팅 메뉴에서 단순 USB 장치 이름으로 부팅되지 않으면, ‘UEFI’로 시작하는 파티션 항목을 선택해 보세요."
                        : "BIOS/UEFI 부팅 메뉴에서 단순 USB 장치 이름으로 부팅되지 않으면, ‘UEFI’로 시작하는 파티션 항목을 선택해 보세요."
                )
                .font(AppFont.subtext)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.blue.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.blue.opacity(0.24), lineWidth: 1)
        )
    }

    private var multiDiskBody: some View {
        let overall = viewModel.overallProgressFraction
        let buildableJobs = viewModel.diskJobs.filter { !$0.isInsufficientCapacity }
        let totalCount = buildableJobs.count
        let doneCount = buildableJobs.filter { $0.isCompleted }.count
        let isAllDone = !viewModel.isCreating && totalCount > 0 && doneCount == totalCount
        let hasAnyError = buildableJobs.contains { $0.hasError }

        return VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 5,
                title: isAllDone ? "설치 디스크 생성 완료" : (viewModel.isCreating ? "Windows 부팅 디스크 동시 생성 중" : "작업 종료"),
                subtitle: viewModel.isCreating
                    ? "먼저 완료된 USB는 아래 카드에서 바로 안전 추출할 수 있습니다."
                    : (hasAnyError ? "일부 또는 전체 작업이 중단되었습니다. 각 디스크 상태를 확인하세요." : "모든 USB를 안전하게 추출한 뒤 분리하세요.")
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Label("전체 진행률 (\(doneCount) / \(totalCount) 완료)", systemImage: isAllDone ? "checkmark.circle.fill" : "externaldrive.fill.badge.plus")
                        .font(AppFont.cardTitle)
                        .foregroundStyle(isAllDone ? .green : AppTheme.primaryText)
                    Spacer()
                    Text("\(Int((overall * 100).rounded()))%")
                        .font(AppFont.progressPercent.monospacedDigit())
                        .foregroundStyle(isAllDone ? .green : .orange)
                }

                ThickProgressBar(
                    fraction: overall,
                    tint: isAllDone ? .green : .orange
                )
            }
            .damdaCard()

            VStack(spacing: 10) {
                ForEach(viewModel.diskJobs) { job in
                    diskJobCard(job)
                }
            }
        }
    }

    private func diskJobCard(_ job: MainViewModel.DiskCreationJob) -> some View {
        let tint: Color = job.isCompleted ? .green : (job.isInsufficientCapacity ? .orange : (job.hasError ? .red : .accentColor))
        let isExpanded = !job.isCompleted || expandedCompletedJobIDs.contains(job.id)

        return VStack(alignment: .leading, spacing: isExpanded ? 10 : 0) {
            HStack(alignment: .center, spacing: 10) {
                Group {
                    if job.isCompleted {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else if job.isInsufficientCapacity {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else if job.hasError {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.red)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("\(job.disk.displayName) (\(job.disk.bsdName))")
                            .font(AppFont.bodyStrong)
                            .foregroundStyle(AppTheme.primaryText)
                        USBPortLabelButton(viewModel: viewModel, disk: job.disk)
                        if job.isCompleted && !isExpanded {
                            Text(job.isEjected ? "· 추출 완료" : "· \(job.disk.formattedSize)")
                                .font(AppFont.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    if isExpanded {
                        Text(job.errorMessage ?? job.statusMessage ?? job.progress.detailMessage)
                            .font(AppFont.caption)
                            .foregroundStyle(job.hasError ? .red : (job.isInsufficientCapacity ? .orange : AppTheme.secondaryText))
                            .lineLimit(2, reservesSpace: true)
                            .truncationMode(.middle)
                    }
                }

                Spacer()

                if job.canEject {
                    if job.isCompleted {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                if expandedCompletedJobIDs.contains(job.id) {
                                    expandedCompletedJobIDs.remove(job.id)
                                } else {
                                    expandedCompletedJobIDs.insert(job.id)
                                }
                            }
                        } label: {
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                                .padding(4)
                        }
                        .buttonStyle(.plain)
                        .help(isExpanded ? "접기" : "세부 정보 보기")
                    }

                    Button {
                        viewModel.ejectDisk(bsdName: job.disk.bsdName)
                    } label: {
                        if job.isEjected {
                            Label("추출 완료", systemImage: "checkmark.circle.fill")
                        } else if job.isEjecting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("안전 추출", systemImage: "eject.fill")
                        }
                    }
                    .font(AppFont.captionMedium)
                    .buttonStyle(.borderedProminent)
                    .tint(job.isEjected ? Color(red: 0.62, green: 0.65, blue: 0.70) : (job.isInsufficientCapacity ? .orange : .green))
                    .controlSize(.regular)
                    .disabled(job.isEjected || job.isEjecting)
                } else {
                    VStack(alignment: .trailing, spacing: 4) {
                        if job.isRunning && viewModel.isMultiDiskMode {
                            Button("취소") {
                                viewModel.requestCancelDiskJob(job)
                            }
                            .font(AppFont.caption)
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help("이 USB 제작만 취소")
                        }
                        Text("\(Int((job.progress.overallFraction * 100).rounded()))%")
                            .font(AppFont.bodyStrong.monospacedDigit())
                            .foregroundStyle(tint)
                    }
                }
            }

            if isExpanded && !job.isInsufficientCapacity {
                ThickProgressBar(fraction: job.progress.overallFraction, tint: tint)

                HStack {
                    Text(job.disk.formattedSize)
                    Spacer()
                    if job.isRunning {
                        if let speed = job.progress.bytesPerSecond, speed > 0 {
                            Text(formatSpeed(speed))
                        }
                        if let eta = job.progress.estimatedSecondsRemaining, eta > 1 {
                            Text("· 약 \(formatDuration(eta)) 남음")
                        }
                    } else if job.isCompleted {
                        Text(job.isEjected ? "분리 가능" : "완료")
                    }
                }
                .font(AppFont.caption.monospacedDigit())
                .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .damdaCard(padding: job.isCompleted && !isExpanded ? 11 : 13)
    }

    @ViewBuilder
    private var singleDiskBody: some View {
        let progress = currentProgress
        let hasError = viewModel.lastError != nil
        let isCompleted = viewModel.isCompleted

        VStack(alignment: .leading, spacing: 14) {
            stepHeader(
                stepNumber: 5,
                title: isCompleted ? "설치 디스크 생성 완료" : (hasError ? "작업 중단됨" : "Windows 부팅 디스크 생성 중"),
                subtitle: isCompleted
                    ? "이제 USB를 안전하게 추출한 뒤 PC에 연결해 UEFI로 부팅할 수 있습니다."
                    : (hasError ? "작업 중 문제가 발생했습니다. 아래 내용을 확인하세요." : "다른 USB를 추가로 연결하면 2개 이상 동시에 제작할 수 있습니다.")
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

            if !isCompleted {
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

private struct USBPortLabelButton: View {
    @Bindable var viewModel: MainViewModel
    let disk: DiskInfo

    @State private var isPresented = false
    @State private var draftLabel = ""

    private let presets = ["왼쪽", "오른쪽", "위", "아래", "앞", "뒤"]

    var body: some View {
        let currentLabel = viewModel.portLabel(for: disk)
        if disk.usbLocationID != nil {
            Button {
                draftLabel = currentLabel ?? ""
                isPresented = true
            } label: {
                if let currentLabel {
                    Text(currentLabel)
                        .font(AppFont.captionMedium)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.indigo.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.indigo)
                } else {
                    Label("위치 설정", systemImage: "mappin.and.ellipse")
                        .font(AppFont.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.chipBackground, in: Capsule())
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .buttonStyle(.plain)
            .help("물리 USB 포트 위치(예: 왼쪽, 오른쪽, 위, 아래)를 직접 입력하거나 선택합니다.")
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("USB 포트 위치 설정")
                        .font(AppFont.bodyStrong)

                    TextField("예: 왼쪽, 오른쪽, 위, 아래 (직접 입력)", text: $draftLabel)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 230)
                        .onSubmit {
                            viewModel.setPortLabel(draftLabel, for: disk)
                            isPresented = false
                        }

                    HStack(spacing: 5) {
                        ForEach(presets, id: \.self) { preset in
                            Button(preset) {
                                draftLabel = preset
                                viewModel.setPortLabel(preset, for: disk)
                                isPresented = false
                            }
                            .font(AppFont.caption)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    if let locationID = disk.usbLocationID {
                        Text("포트 ID: \(locationID)")
                            .font(AppFont.monoCaption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    HStack {
                        if currentLabel != nil {
                            Button("지우기") {
                                viewModel.setPortLabel("", for: disk)
                                isPresented = false
                            }
                            .font(AppFont.captionMedium)
                        }
                        Spacer()
                        Button("취소") {
                            isPresented = false
                        }
                        .font(AppFont.captionMedium)
                        Button("저장") {
                            viewModel.setPortLabel(draftLabel, for: disk)
                            isPresented = false
                        }
                        .font(AppFont.captionMedium)
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(14)
            }
        }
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
