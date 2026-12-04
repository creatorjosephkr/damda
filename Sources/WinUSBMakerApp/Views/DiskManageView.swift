import SwiftUI
import WinUSBCore

struct DiskManageView: View {
    @Bindable var viewModel: MainViewModel
    @State private var isRepartitionExpanded = false

    private let barPalette: [Color] = [.blue, .teal, .orange, .purple]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DiskSelectorCardView(
                title: "대상 USB 드라이브",
                disks: viewModel.availableDisks,
                selectedDiskID: $viewModel.selectedDiskID,
                includeNonRemovableExternal: $viewModel.includeNonRemovableExternal,
                selectedDisk: viewModel.selectedDisk,
                isoInfo: nil,
                isLoading: viewModel.isLoadingDisks,
                isCapacitySufficient: true,
                diskError: viewModel.diskError,
                isDisabled: viewModel.isBusy,
                onRefresh: {
                    Task { await viewModel.refreshDisks() }
                }
            )

            if let disk = viewModel.selectedDisk {
                partitionListCard(for: disk)
                wholeDiskFormatCard(for: disk)
                multiPartitionCard(for: disk)
            }
        }
        .sheet(item: $viewModel.partitionToFormat) { partition in
            singlePartitionFormatSheet(partition: partition)
        }
    }

    // MARK: - Current Partitions Card

    private func partitionListCard(for disk: DiskInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("현재 파티션 구성", systemImage: "rectangle.split.3x1")
                    .font(AppFont.cardTitle)
                Spacer()
                Text("\(disk.partitionMapDisplayName) · \(disk.formattedSize)")
                    .font(AppFont.captionMedium)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(AppTheme.chipBackground, in: Capsule())
                    .foregroundStyle(AppTheme.secondaryText)
            }

            if disk.partitions.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.minus")
                        .font(.title3)
                        .foregroundStyle(AppTheme.secondaryText)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("감지된 파티션이 없습니다.")
                            .font(AppFont.bodyStrong)
                        Text("아래 'USB 전체 포맷'에서 새 파일시스템으로 초기화할 수 있습니다.")
                            .font(AppFont.subtext)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Spacer()
                }
                .damdaInset()
            } else {
                partitionBar(for: disk)

                VStack(spacing: 8) {
                    ForEach(Array(disk.partitions.enumerated()), id: \.element.id) { idx, part in
                        partitionRow(part, color: part.isEFI ? .gray : barPalette[idx % barPalette.count])
                    }
                }
            }
        }
        .damdaCard()
    }

    private func partitionBar(for disk: DiskInfo) -> some View {
        let total = max(Double(disk.totalSize), 1)
        return GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(disk.partitions.enumerated()), id: \.element.id) { idx, part in
                    let fraction = max(Double(part.size) / total, 0.04)
                    let color: Color = part.isEFI ? .gray.opacity(0.55) : barPalette[idx % barPalette.count]
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(color)
                        .frame(width: max(8, (geo.size.width - CGFloat(max(disk.partitions.count - 1, 0) * 2)) * fraction))
                        .help("\(part.displayTitle) (\(part.bsdName)) · \(part.formattedSize)")
                }
            }
        }
        .frame(height: 14)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private func partitionRow(_ part: PartitionInfo, color: Color) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 11, height: 11)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(part.displayTitle)
                        .font(AppFont.bodyStrong)
                        .lineLimit(1)
                    Text(part.bsdName)
                        .font(AppFont.monoCaption)
                        .foregroundStyle(AppTheme.secondaryText)
                    if part.isEFI {
                        Text("시스템 EFI")
                            .font(AppFont.captionMedium)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.chipBackground, in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    Text(part.formattedSize)
                    Text("·")
                    Text(part.contentType)
                    Text("·")
                    Text(part.isMounted ? "마운트됨" : "마운트 안 됨")
                        .foregroundStyle(part.isMounted ? .green : AppTheme.secondaryText)
                }
                .font(AppFont.caption)
                .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            if !part.isEFI {
                Button(part.isMounted ? "해제" : "마운트") {
                    if part.isMounted {
                        viewModel.unmountPartition(part)
                    } else {
                        viewModel.mountPartition(part)
                    }
                }
                .font(AppFont.captionMedium)
                .controlSize(.regular)
                .disabled(viewModel.isBusy)

                Button("포맷") {
                    viewModel.beginFormatPartition(part)
                }
                .font(AppFont.captionMedium)
                .controlSize(.regular)
                .disabled(viewModel.isBusy)

                Button(role: .destructive) {
                    viewModel.requestDeletePartition(part)
                } label: {
                    Image(systemName: "trash")
                }
                .controlSize(.regular)
                .disabled(viewModel.isBusy)
                .help("이 파티션을 삭제하여 여유 공간으로 만듭니다")
            } else {
                Text("보호됨")
                    .font(AppFont.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .help("EFI 시스템 파티션은 아래 'USB 전체 포맷'으로만 초기화할 수 있습니다.")
            }
        }
        .damdaInset(padding: 11, cornerRadius: 10)
    }

    // MARK: - Whole Disk Format Card

    private func wholeDiskFormatCard(for disk: DiskInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("USB 전체 포맷 (단일 파티션 초기화)", systemImage: "eraser.fill")
                .font(AppFont.cardTitle)

            VStack(alignment: .leading, spacing: 6) {
                Text("파일시스템")
                    .font(AppFont.bodyStrong)
                Picker("파일시스템", selection: $viewModel.formatFileSystem) {
                    ForEach(DiskFileSystem.allCases) { fs in
                        Text(fs.displayName).tag(fs)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(viewModel.isBusy)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("파티션 방식")
                        .font(AppFont.bodyStrong)
                    Spacer()
                    if viewModel.formatFileSystem.requiresGPT {
                        Text("APFS는 GPT만 지원")
                            .font(AppFont.captionMedium)
                            .foregroundStyle(.orange)
                    }
                }
                Picker("파티션 방식", selection: $viewModel.formatScheme) {
                    ForEach(PartitionScheme.allCases) { scheme in
                        Text(scheme.displayName).tag(scheme)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .disabled(viewModel.isBusy || viewModel.formatFileSystem.requiresGPT)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("볼륨 이름")
                        .font(AppFont.bodyStrong)
                    Spacer()
                    Text("\(viewModel.formatLabel.count)/\(viewModel.formatFileSystem.maxLabelLength)")
                        .font(AppFont.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                }

                TextField("DAMDA_USB", text: Binding(
                    get: { viewModel.formatLabel },
                    set: { viewModel.formatLabel = viewModel.formatFileSystem.sanitizeLabel($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .font(AppFont.monoBody)
                .disabled(viewModel.isBusy)

                if let err = viewModel.formatLabelValidationError {
                    Text(err)
                        .font(AppFont.subtext)
                        .foregroundStyle(.red)
                } else {
                    Text(viewModel.formatFileSystem.labelHint)
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }

            HStack {
                Text("\(disk.displayName)의 모든 파티션을 지우고 새로 구성합니다.")
                    .font(AppFont.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Button(role: .destructive) {
                    viewModel.requestEraseWholeDisk()
                } label: {
                    Label("전체 파티션 삭제 후 포맷", systemImage: "trash.slash.fill")
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(viewModel.isBusy || viewModel.formatLabelValidationError != nil)
            }
        }
        .damdaCard()
    }

    // MARK: - Multi-Partition Split Card

    private func multiPartitionCard(for disk: DiskInfo) -> some View {
        DisclosureGroup(isExpanded: $isRepartitionExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("파티션 테이블 방식")
                        .font(AppFont.bodyStrong)
                    Picker("파티션 테이블 방식", selection: $viewModel.repartitionScheme) {
                        ForEach(PartitionScheme.allCases) { scheme in
                            Text(scheme.displayName).tag(scheme)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .disabled(viewModel.isBusy)
                }

                VStack(spacing: 8) {
                    ForEach($viewModel.partitionSpecs) { $spec in
                        HStack(spacing: 8) {
                            TextField("이름", text: Binding(
                                get: { spec.name },
                                set: { spec.name = spec.fileSystem.sanitizeLabel($0) }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(AppFont.monoBody)
                            .frame(width: 128)
                            .disabled(viewModel.isBusy)

                            Picker("", selection: Binding(
                                get: { spec.fileSystem },
                                set: { newFS in
                                    spec.fileSystem = newFS
                                    spec.name = newFS.sanitizeLabel(spec.name)
                                    if newFS.requiresGPT {
                                        viewModel.repartitionScheme = .gpt
                                    }
                                }
                            )) {
                                ForEach(DiskFileSystem.allCases) { fs in
                                    Text(fs.shortName).tag(fs)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 104)
                            .disabled(viewModel.isBusy)

                            Stepper(value: $spec.sizePercent, in: 5...95, step: 5) {
                                Text("\(spec.sizePercent)%")
                                    .font(AppFont.subtext.monospacedDigit())
                                    .frame(width: 42, alignment: .trailing)
                            }
                            .disabled(viewModel.isBusy)

                            Spacer()

                            if viewModel.partitionSpecs.count > 1 {
                                Button(role: .destructive) {
                                    viewModel.removePartitionSpec(id: spec.id)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                }
                                .buttonStyle(.borderless)
                                .disabled(viewModel.isBusy)
                            }
                        }
                        .damdaInset(padding: 9, cornerRadius: 10)
                    }
                }

                HStack {
                    Button {
                        viewModel.addPartitionSpec()
                    } label: {
                        Label("파티션 추가", systemImage: "plus")
                    }
                    .font(AppFont.captionMedium)
                    .controlSize(.regular)
                    .disabled(viewModel.isBusy || viewModel.partitionSpecs.count >= 4)

                    Button("균등 분배") {
                        viewModel.balancePartitionPercents()
                    }
                    .font(AppFont.captionMedium)
                    .controlSize(.regular)
                    .disabled(viewModel.isBusy)

                    Spacer()

                    Text("합계: \(viewModel.partitionPercentSum)%")
                        .font(AppFont.subtext.monospacedDigit().weight(.semibold))
                        .foregroundStyle(viewModel.partitionPercentSum == 100 ? .green : .red)
                }

                if let err = viewModel.repartitionValidationError {
                    Text(err)
                        .font(AppFont.subtext)
                        .foregroundStyle(.red)
                }

                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        viewModel.requestRepartitionDisk()
                    } label: {
                        Label("파티션 분할 실행", systemImage: "square.split.2x1.fill")
                    }
                    .font(AppFont.bodyStrong)
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isBusy || viewModel.repartitionValidationError != nil)
                }
            }
            .padding(.top, 10)
        } label: {
            HStack {
                Label("다중 파티션 분할 (최대 4개)", systemImage: "square.split.2x1")
                    .font(AppFont.cardTitle)
                Spacer()
                Text("\(viewModel.partitionSpecs.count)개 구성")
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .damdaCard()
    }

    // MARK: - Single Partition Format Sheet

    private func singlePartitionFormatSheet(partition: PartitionInfo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("개별 파티션 포맷: \(partition.displayTitle) (\(partition.bsdName))")
                .font(AppFont.cardTitle)

            Text("용량: \(partition.formattedSize) · 기존 파티션 구조는 유지되고 이 파티션의 데이터만 초기화됩니다.")
                .font(AppFont.subtext)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("파일시스템")
                    .font(AppFont.bodyStrong)
                Picker("파일시스템", selection: $viewModel.singlePartitionFS) {
                    ForEach(DiskFileSystem.allCases) { fs in
                        Text(fs.displayName).tag(fs)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("새 볼륨 이름")
                        .font(AppFont.bodyStrong)
                    Spacer()
                    Text("\(viewModel.singlePartitionLabel.count)/\(viewModel.singlePartitionFS.maxLabelLength)")
                        .font(AppFont.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                }
                TextField("UNTITLED", text: Binding(
                    get: { viewModel.singlePartitionLabel },
                    set: { viewModel.singlePartitionLabel = viewModel.singlePartitionFS.sanitizeLabel($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .font(AppFont.monoBody)

                if let err = viewModel.singlePartitionLabelValidationError {
                    Text(err)
                        .font(AppFont.subtext)
                        .foregroundStyle(.red)
                } else {
                    Text(viewModel.singlePartitionFS.labelHint)
                        .font(AppFont.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }

            HStack {
                Spacer()
                Button("취소", role: .cancel) {
                    viewModel.partitionToFormat = nil
                }
                .font(AppFont.bodyStrong)
                Button("포맷 확인", role: .destructive) {
                    viewModel.requestFormatPartitionConfirm()
                }
                .font(AppFont.bodyStrong)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(viewModel.singlePartitionLabelValidationError != nil)
            }
            .padding(.top, 4)
        }
        .font(AppFont.body)
        .padding(20)
        .frame(width: 450)
        .background(AppTheme.canvasBackground)
        .preferredColorScheme(.light)
    }
}
