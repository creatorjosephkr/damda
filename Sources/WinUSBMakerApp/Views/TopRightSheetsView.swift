import SwiftUI
import WinUSBCore

// MARK: - Top-Right Sheet: USB 파티션 · 포맷 관리

struct DiskManageSheetView: View {
    @Bindable var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("USB 파티션 · 포맷")
                        .font(AppFont.stepTitle)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("파티션 삭제, 포맷, 다중 파티션 분할을 관리합니다.")
                        .font(AppFont.subtext)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                Spacer()
                Button("닫기") {
                    dismiss()
                }
                .font(AppFont.bodyStrong)
                .disabled(viewModel.isManagingDisk)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(AppTheme.canvasBackground)

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            ScrollView {
                DiskManageView(viewModel: viewModel)
                    .padding(18)
            }

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 8) {
                if viewModel.isManagingDisk {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(viewModel.diskManageProgressText ?? "작업을 처리하는 중...")
                            .font(AppFont.subtext)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                } else if let error = viewModel.diskManageError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(AppFont.subtext)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let success = viewModel.diskManageSuccess {
                    Label(success, systemImage: "checkmark.circle.fill")
                        .font(AppFont.subtext)
                        .foregroundStyle(.green)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Text(viewModel.selectedDisk.map { "\($0.displayName) (\($0.bsdName))" } ?? "선택된 USB 드라이브 없음")
                        .font(AppFont.subtext)
                        .foregroundStyle(AppTheme.secondaryText)
                    Spacer()
                    Button {
                        viewModel.ejectSelectedDiskFromManageTab()
                    } label: {
                        Label("USB 안전 추출", systemImage: "eject.fill")
                    }
                    .font(AppFont.bodyStrong)
                    .disabled(viewModel.selectedDisk == nil || viewModel.isBusy)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(AppTheme.canvasBackground)
        }
        .font(AppFont.body)
        .frame(width: 620, height: 740)
        .background(AppTheme.canvasBackground)
        .preferredColorScheme(.light)
        .interactiveDismissDisabled(viewModel.isManagingDisk)
        .alert(item: $viewModel.pendingDiskAction) { action in
            diskActionAlert(for: action)
        }
    }

    private func diskActionAlert(for action: MainViewModel.PendingDiskAction) -> Alert {
        let diskSummary = viewModel.selectedDisk.map { "\($0.displayName) (\($0.devicePath), \($0.formattedSize))" } ?? "선택한 드라이브"

        switch action {
        case .eraseWholeDisk:
            return Alert(
                title: Text("USB 전체를 포맷하시겠습니까?"),
                message: Text(
                    """
                    \(diskSummary)의 모든 파티션과 데이터가 완전히 삭제되고, \(viewModel.formatFileSystem.shortName)(\(viewModel.formatScheme.diskutilArgument)) · '\(viewModel.formatLabel)' 볼륨으로 초기화됩니다.
                    """
                ),
                primaryButton: .destructive(Text("포맷 실행")) {
                    viewModel.executePendingDiskAction()
                },
                secondaryButton: .cancel(Text("취소"))
            )

        case .deletePartition(let part):
            return Alert(
                title: Text("파티션 '\(part.displayTitle)'을(를) 삭제하시겠습니까?"),
                message: Text(
                    """
                    파티션 \(part.devicePath) (\(part.formattedSize))의 모든 데이터가 영구 삭제되며 여유 공간으로 전환됩니다.
                    """
                ),
                primaryButton: .destructive(Text("파티션 삭제")) {
                    viewModel.executePendingDiskAction()
                },
                secondaryButton: .cancel(Text("취소"))
            )

        case .formatPartition(let part):
            return Alert(
                title: Text("파티션 '\(part.displayTitle)'을(를) 포맷하시겠습니까?"),
                message: Text(
                    """
                    파티션 \(part.devicePath) (\(part.formattedSize))의 모든 데이터가 삭제되고 \(viewModel.singlePartitionFS.shortName) · '\(viewModel.singlePartitionLabel)'으로 포맷됩니다.
                    """
                ),
                primaryButton: .destructive(Text("포맷 실행")) {
                    viewModel.executePendingDiskAction()
                },
                secondaryButton: .cancel(Text("취소"))
            )

        case .repartitionDisk:
            let desc = viewModel.partitionSpecs.map { "\($0.name)(\($0.fileSystem.shortName) \($0.sizePercent)%)" }.joined(separator: ", ")
            return Alert(
                title: Text("USB를 \(viewModel.partitionSpecs.count)개 파티션으로 재분할하시겠습니까?"),
                message: Text(
                    """
                    \(diskSummary)의 기존 모든 데이터가 삭제되고 \(viewModel.repartitionScheme.diskutilArgument) 방식으로 재분할됩니다.
                    구성: \(desc)
                    """
                ),
                primaryButton: .destructive(Text("재분할 실행")) {
                    viewModel.executePendingDiskAction()
                },
                secondaryButton: .cancel(Text("취소"))
            )
        }
    }
}

// MARK: - Top-Right Sheet: 고급 설정

struct AdvancedSettingsSheetView: View {
    @Bindable var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss

    private let splitSizes = [3500, 3800, 4000]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("고급 설정")
                        .font(AppFont.stepTitle)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("UEFI 파티션 방식, WIM 분할 크기, 드라이브 표시 옵션을 조정합니다.")
                        .font(AppFont.subtext)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                Spacer()
                Button("완료") {
                    dismiss()
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(AppTheme.canvasBackground)

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("파티션 방식 (UEFI)")
                        .font(AppFont.cardTitle)
                    Picker("파티션 방식", selection: $viewModel.options.partitionScheme) {
                        ForEach(PartitionScheme.allCases) { scheme in
                            Text(scheme.displayName).tag(scheme)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    Text("최신 Windows 10/11 PC는 GPT를 권장하며, 일부 구형 UEFI 보드에서는 MBR이 필요할 수 있습니다.")
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .damdaCard(padding: 14)

                VStack(alignment: .leading, spacing: 8) {
                    Text("4GB 초과 install.wim 분할 크기")
                        .font(AppFont.cardTitle)
                    Picker("WIM 분할 크기", selection: $viewModel.options.wimSplitSizeMB) {
                        ForEach(splitSizes, id: \.self) { mb in
                            Text("\(mb) MiB").tag(mb)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    Text("FAT32 단일 파일 제한(4 GiB) 미만으로 분할하기 위해 기본 3800 MiB를 권장합니다.")
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .damdaCard(padding: 14)

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("외장 SSD/HDD 드라이브 목록에 포함", isOn: $viewModel.includeNonRemovableExternal)
                        .font(AppFont.bodyStrong)
                    Text("기본적으로 안전을 위해 이동식 USB 메모리만 표시합니다. 외장 SSD를 사용할 때만 켜세요.")
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .damdaCard(padding: 14)

                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("wimlib 엔진 상태")
                            .font(AppFont.bodyStrong)
                        Text(viewModel.wimlibVersion ?? "wimlib-imagex를 찾을 수 없음")
                            .font(AppFont.caption)
                            .foregroundStyle(viewModel.wimlibURL == nil ? .red : AppTheme.secondaryText)
                    }
                    Spacer()
                    Button("다시 확인") {
                        viewModel.checkWimlib()
                    }
                    .font(AppFont.captionMedium)
                    .controlSize(.regular)
                }
                .damdaCard(padding: 14)
            }
            .padding(18)
        }
        .font(AppFont.body)
        .frame(width: 500)
        .background(AppTheme.canvasBackground)
        .preferredColorScheme(.light)
        .disabled(viewModel.isBusy)
    }
}
