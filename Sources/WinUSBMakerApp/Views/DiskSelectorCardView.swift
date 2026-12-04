import SwiftUI
import WinUSBCore

struct DiskSelectorCardView: View {
    var title: String = "2. 대상 USB 드라이브"
    let disks: [DiskInfo]
    @Binding var selectedDiskID: String?
    @Binding var includeNonRemovableExternal: Bool
    let selectedDisk: DiskInfo?
    let isoInfo: WindowsISOInfo?
    let isLoading: Bool
    let isCapacitySufficient: Bool
    let diskError: String?
    let isDisabled: Bool
    let onRefresh: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: "externaldrive.connected.to.line.below")
                    .font(AppFont.cardTitle)

                Spacer()

                Button {
                    onRefresh()
                } label: {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("새로고침", systemImage: "arrow.clockwise")
                            .labelStyle(.iconOnly)
                    }
                }
                .buttonStyle(.borderless)
                .help("외장 드라이브 목록 새로고침")
                .disabled(isDisabled || isLoading)
            }

            if disks.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.questionmark")
                        .font(.title3)
                        .foregroundStyle(AppTheme.secondaryText)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("연결된 이동식 USB 드라이브가 없습니다.")
                            .font(AppFont.bodyStrong)
                        Text("8GB 이상의 USB 메모리를 연결하면 자동으로 목록에 나타납니다.")
                            .font(AppFont.subtext)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Spacer()
                }
                .damdaInset()
            } else {
                Picker("대상 드라이브", selection: $selectedDiskID) {
                    ForEach(disks) { disk in
                        Text(disk.pickerTitle)
                            .tag(Optional(disk.bsdName))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(isDisabled)

                if let disk = selectedDisk {
                    HStack(spacing: 8) {
                        Text("장치: \(disk.devicePath)")
                        Text("·")
                        Text("연결: \(disk.busProtocol)")
                        if !disk.mountedVolumeNames.isEmpty {
                            Text("·")
                            Text("볼륨: \(disk.mountedVolumeNames.joined(separator: ", "))")
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .font(AppFont.caption)
                    .foregroundStyle(AppTheme.secondaryText)

                    if !disk.isRecommendedSize {
                        Label("최소 8GB 이상의 USB 드라이브 사용을 권장합니다.", systemImage: "exclamationmark.triangle.fill")
                            .font(AppFont.subtext)
                            .foregroundStyle(.orange)
                    }

                    if !isCapacitySufficient, let iso = isoInfo {
                        Label("선택한 USB 용량(\(disk.formattedSize))이 ISO 내용(\(iso.formattedContentSize))보다 작습니다.", systemImage: "xmark.octagon.fill")
                            .font(AppFont.subtext)
                            .foregroundStyle(.red)
                    }
                }
            }

            Toggle("외장 SSD/HDD 포함 (고급)", isOn: $includeNonRemovableExternal)
                .font(AppFont.subtext)
                .disabled(isDisabled)

            if includeNonRemovableExternal {
                Label("외장 SSD/HDD가 목록에 표시됩니다. 백업 드라이브를 잘못 선택하면 모든 데이터가 삭제되니 주의하세요.", systemImage: "exclamationmark.shield.fill")
                    .font(AppFont.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let diskError {
                Label(diskError, systemImage: "exclamationmark.triangle.fill")
                    .font(AppFont.subtext)
                    .foregroundStyle(.red)
            }
        }
        .damdaCard()
    }
}
