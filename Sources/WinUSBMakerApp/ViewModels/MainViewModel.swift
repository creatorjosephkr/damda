import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers
import WinUSBCore

@MainActor
@Observable
final class MainViewModel {
    enum WizardStep: Int, CaseIterable, Identifiable {
        case selectISO = 0
        case selectDisk = 1
        case bypassOptions = 2
        case reviewAndStart = 3
        case creating = 4

        var id: Int { rawValue }

        var number: Int { rawValue + 1 }

        var title: String {
            switch self {
            case .selectISO: return "ISO 파일 불러오기"
            case .selectDisk: return "USB 디스크 선택"
            case .bypassOptions: return "Windows 11 우회 설정"
            case .reviewAndStart: return "디스크 이름 입력 및 시작"
            case .creating: return "부팅 디스크 생성"
            }
        }

        var shortTitle: String {
            switch self {
            case .selectISO: return "ISO"
            case .selectDisk: return "USB"
            case .bypassOptions: return "우회 설정"
            case .reviewAndStart: return "이름·시작"
            case .creating: return "생성"
            }
        }
    }

    enum PendingDiskAction: Identifiable {
        case eraseWholeDisk
        case deletePartition(PartitionInfo)
        case formatPartition(PartitionInfo)
        case repartitionDisk

        var id: String {
            switch self {
            case .eraseWholeDisk: return "eraseWholeDisk"
            case .deletePartition(let p): return "delete-\(p.bsdName)"
            case .formatPartition(let p): return "format-\(p.bsdName)"
            case .repartitionDisk: return "repartitionDisk"
            }
        }
    }

    // Navigation & Sheets
    var currentStep: WizardStep = .selectISO
    var showDiskManageSheet = false
    var showAdvancedSettingsSheet = false
    var showSponsorSheet = false
    var showPrivacyPolicySheet = false
    private let isoDownloadWindowController = ISODownloadWindowController()

    func openISODownloadWindow() {
        isoDownloadWindowController.show(viewModel: self)
    }

    // ISO state
    var selectedISO: WindowsISOInfo?
    var isInspectingISO = false
    var isoError: String?

    // Disk state
    var availableDisks: [DiskInfo] = []
    var selectedDiskID: String?
    var includeNonRemovableExternal = false {
        didSet {
            if oldValue != includeNonRemovableExternal {
                Task { await refreshDisks() }
            }
        }
    }
    var isLoadingDisks = false
    var diskError: String?

    // Windows USB Creation options & state
    var options = CreationOptions()
    var wimlibURL: URL?
    var wimlibVersion: String?
    var hasCheckedWimlib = false

    var isCreating = false
    var progress: CreationProgress?
    var lastCreatedDiskBSDName: String?
    var didEjectCompletedDisk = false
    var isEjectingCompletedDisk = false
    var lastError: String?
    var statusMessage: String?
    var showEraseConfirmation = false

    // USB Partition & Format management state
    var isManagingDisk = false
    var diskManageProgressText: String?
    var diskManageSuccess: String?
    var diskManageError: String?

    var formatFileSystem: DiskFileSystem = .exfat {
        didSet {
            if formatFileSystem.requiresGPT {
                formatScheme = .gpt
            }
            let sanitized = formatFileSystem.sanitizeLabel(formatLabel)
            if sanitized != formatLabel {
                formatLabel = sanitized
            }
        }
    }
    var formatScheme: PartitionScheme = .gpt
    var formatLabel: String = "DAMDA_USB"

    var partitionToFormat: PartitionInfo?
    var singlePartitionFS: DiskFileSystem = .exfat {
        didSet {
            let sanitized = singlePartitionFS.sanitizeLabel(singlePartitionLabel)
            if sanitized != singlePartitionLabel {
                singlePartitionLabel = sanitized
            }
        }
    }
    var singlePartitionLabel: String = "UNTITLED"

    var repartitionScheme: PartitionScheme = .gpt
    var partitionSpecs: [PartitionSpec] = [
        PartitionSpec(name: "DATA", fileSystem: .exfat, sizePercent: 50),
        PartitionSpec(name: "BACKUP", fileSystem: .exfat, sizePercent: 50)
    ]

    var pendingDiskAction: PendingDiskAction?

    private var diskWatcher: DiskWatcher?
    private var creationTask: Task<Void, Never>?
    private var hasStarted = false

    var isBusy: Bool {
        isCreating || isManagingDisk
    }

    var selectedDisk: DiskInfo? {
        guard let selectedDiskID else { return nil }
        return availableDisks.first { $0.bsdName == selectedDiskID }
    }

    var labelValidationError: String? {
        CreationOptions.validateFAT32Label(options.volumeLabel)
    }

    var formatLabelValidationError: String? {
        formatFileSystem.validateLabel(formatLabel)
    }

    var singlePartitionLabelValidationError: String? {
        singlePartitionFS.validateLabel(singlePartitionLabel)
    }

    var repartitionValidationError: String? {
        PartitionSpec.validate(partitionSpecs, scheme: repartitionScheme)
    }

    var partitionPercentSum: Int {
        partitionSpecs.reduce(0) { $0 + $1.sizePercent }
    }

    var isDiskCapacitySufficient: Bool {
        guard let disk = selectedDisk, let iso = selectedISO else { return true }
        let margin: UInt64 = 128 * 1024 * 1024
        return disk.totalSize >= iso.totalContentSize + margin
    }

    var missingWimlibBlocksCreation: Bool {
        (selectedISO?.needsWIMSplit ?? false) && wimlibURL == nil
    }

    var canAdvanceFromStep1: Bool {
        selectedISO != nil && !isInspectingISO && !missingWimlibBlocksCreation
    }

    var canAdvanceFromStep2: Bool {
        selectedDisk != nil && isDiskCapacitySufficient
    }

    var canAdvanceFromCurrentStep: Bool {
        guard !isBusy else { return false }
        switch currentStep {
        case .selectISO:
            return canAdvanceFromStep1
        case .selectDisk:
            return canAdvanceFromStep2
        case .bypassOptions:
            return true
        case .reviewAndStart:
            return canStartCreation
        case .creating:
            return false
        }
    }

    var canStartCreation: Bool {
        selectedISO != nil
            && selectedDisk != nil
            && !isInspectingISO
            && !isBusy
            && labelValidationError == nil
            && isDiskCapacitySufficient
            && !missingWimlibBlocksCreation
    }

    var isCompleted: Bool {
        progress?.stage == .completed && !isCreating && lastError == nil
    }

    func goToNextStep() {
        guard canAdvanceFromCurrentStep else { return }
        switch currentStep {
        case .selectISO:
            currentStep = .selectDisk
        case .selectDisk:
            currentStep = .bypassOptions
        case .bypassOptions:
            currentStep = .reviewAndStart
        case .reviewAndStart:
            requestStartCreation()
        case .creating:
            break
        }
    }

    func goToPreviousStep() {
        guard !isBusy else { return }
        switch currentStep {
        case .selectISO:
            break
        case .selectDisk:
            currentStep = .selectISO
        case .bypassOptions:
            currentStep = .selectDisk
        case .reviewAndStart:
            currentStep = .bypassOptions
        case .creating:
            returnToReviewStep()
        }
    }

    func jumpToStep(_ step: WizardStep) {
        guard !isCreating, currentStep != .creating, step.rawValue < currentStep.rawValue else { return }
        currentStep = step
    }

    func returnToReviewStep() {
        guard !isCreating else { return }
        progress = nil
        lastError = nil
        statusMessage = nil
        didEjectCompletedDisk = false
        isEjectingCompletedDisk = false
        currentStep = .reviewAndStart
    }

    func resetWizardToStart() {
        guard !isCreating else { return }
        progress = nil
        lastError = nil
        statusMessage = nil
        lastCreatedDiskBSDName = nil
        didEjectCompletedDisk = false
        isEjectingCompletedDisk = false
        currentStep = .selectISO
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true

        checkWimlib()
        Task { await refreshDisks() }

        let watcher = DiskWatcher { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isBusy else { return }
                await self.refreshDisks()
            }
        }
        watcher.start()
        diskWatcher = watcher
    }

    func checkWimlib() {
        let located = WimlibLocator.locate()
        wimlibURL = located
        hasCheckedWimlib = true

        if let located {
            Task { [weak self] in
                let version = await WimlibLocator.versionString(at: located)
                self?.wimlibVersion = version
            }
        } else {
            wimlibVersion = nil
        }
    }

    func pickISOFile() {
        let panel = NSOpenPanel()
        panel.title = "Windows ISO 파일 선택"
        panel.message = "부팅 USB를 만들 Windows 10/11 ISO 이미지를 선택하세요."
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let isoType = UTType(filenameExtension: "iso") {
            panel.allowedContentTypes = [isoType]
        }

        if panel.runModal() == .OK, let url = panel.url {
            selectISO(url: url)
        }
    }

    func selectISO(url: URL) {
        guard !isBusy else { return }
        guard url.pathExtension.lowercased() == "iso" else {
            isoError = "ISO 확장자(.iso) 파일만 선택할 수 있습니다."
            selectedISO = nil
            return
        }

        isInspectingISO = true
        isoError = nil
        selectedISO = nil
        lastError = nil
        statusMessage = nil
        if isCompleted {
            progress = nil
        }

        let currentWimlib = wimlibURL
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await ISOInspector.inspectISO(at: url, wimlibURL: currentWimlib)
                self.selectedISO = info
                if let recommended = info.recommendedVolumeLabel {
                    self.options.volumeLabel = recommended
                }
                self.isoError = nil
            } catch {
                self.selectedISO = nil
                self.isoError = error.localizedDescription
            }
            self.isInspectingISO = false
        }
    }

    func refreshDisks() async {
        isLoadingDisks = true
        diskError = nil
        defer { isLoadingDisks = false }

        do {
            let disks = try await DiskManager.listExternalDisks(
                includeNonRemovableExternal: includeNonRemovableExternal
            )
            availableDisks = disks
            if let currentID = selectedDiskID, disks.contains(where: { $0.bsdName == currentID }) {
                // Keep existing selection
            } else {
                selectedDiskID = disks.first?.bsdName
            }
        } catch {
            diskError = error.localizedDescription
        }
    }

    // MARK: - Windows USB Creation

    func requestStartCreation() {
        guard canStartCreation else { return }
        lastError = nil
        statusMessage = nil
        showEraseConfirmation = true
    }

    func confirmAndStartCreation() {
        guard let iso = selectedISO, let disk = selectedDisk else { return }
        showEraseConfirmation = false
        currentStep = .creating
        isCreating = true
        lastError = nil
        statusMessage = nil
        lastCreatedDiskBSDName = nil
        didEjectCompletedDisk = false
        isEjectingCompletedDisk = false
        progress = CreationProgress(
            stage: .preparing,
            overallFraction: 0.0,
            stageFraction: 0.0,
            bytesWritten: 0,
            totalBytes: iso.totalContentSize,
            detailMessage: "작업을 초기화하는 중..."
        )

        let capturedOptions = options
        let capturedWimlib = wimlibURL
        let allowNonRemovable = includeNonRemovableExternal

        creationTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await USBCreationEngine.createBootableUSB(
                    isoInfo: iso,
                    targetDisk: disk,
                    options: capturedOptions,
                    wimlibURL: capturedWimlib,
                    allowNonRemovableExternal: allowNonRemovable
                ) { [weak self] snapshot in
                    Task { @MainActor [weak self] in
                        self?.progress = snapshot
                    }
                }
                self.lastCreatedDiskBSDName = disk.bsdName
            } catch is CancellationError {
                self.lastError = WinUSBError.cancelled.localizedDescription
            } catch let error as WinUSBError {
                self.lastError = error.localizedDescription
            } catch {
                self.lastError = error.localizedDescription
            }

            self.isCreating = false
            self.creationTask = nil
            await self.refreshDisks()
        }
    }

    func cancelCreation() {
        creationTask?.cancel()
    }

    func ejectCompletedDisk() {
        guard !didEjectCompletedDisk,
              !isEjectingCompletedDisk,
              let bsdName = lastCreatedDiskBSDName ?? selectedDisk?.bsdName else { return }

        isEjectingCompletedDisk = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isEjectingCompletedDisk = false }
            do {
                try await DiskManager.ejectDisk(bsdName: bsdName)
                self.didEjectCompletedDisk = true
                self.statusMessage = "\(bsdName) 드라이브가 안전하게 추출되었습니다. 이제 USB를 분리해도 됩니다."
                await self.refreshDisks()
            } catch {
                self.lastError = error.localizedDescription
            }
        }
    }

    func ejectSelectedDiskFromManageTab() {
        guard let disk = selectedDisk, !isBusy else { return }
        diskManageError = nil
        diskManageSuccess = nil
        Task { [weak self] in
            guard let self else { return }
            do {
                try await DiskManager.ejectDisk(bsdName: disk.bsdName)
                self.diskManageSuccess = "\(disk.displayName) (\(disk.bsdName)) 드라이브가 안전하게 추출되었습니다."
                await self.refreshDisks()
            } catch {
                self.diskManageError = error.localizedDescription
            }
        }
    }

    func resetCreationState() {
        progress = nil
        lastError = nil
        statusMessage = nil
        lastCreatedDiskBSDName = nil
        didEjectCompletedDisk = false
        isEjectingCompletedDisk = false
    }

    // MARK: - USB Partition & Format Management

    func requestEraseWholeDisk() {
        guard selectedDisk != nil, !isBusy, formatLabelValidationError == nil else { return }
        diskManageError = nil
        diskManageSuccess = nil
        pendingDiskAction = .eraseWholeDisk
    }

    func requestDeletePartition(_ partition: PartitionInfo) {
        guard !isBusy, !partition.isEFI else { return }
        diskManageError = nil
        diskManageSuccess = nil
        pendingDiskAction = .deletePartition(partition)
    }

    func beginFormatPartition(_ partition: PartitionInfo) {
        guard !isBusy, !partition.isEFI else { return }
        diskManageError = nil
        diskManageSuccess = nil
        let initialFS: DiskFileSystem = .exfat
        singlePartitionFS = initialFS
        if let name = partition.volumeName, !name.isEmpty {
            singlePartitionLabel = initialFS.sanitizeLabel(name)
            if singlePartitionLabel.isEmpty {
                singlePartitionLabel = "UNTITLED"
            }
        } else {
            singlePartitionLabel = "UNTITLED"
        }
        partitionToFormat = partition
    }

    func requestFormatPartitionConfirm() {
        guard let partition = partitionToFormat, singlePartitionLabelValidationError == nil else { return }
        partitionToFormat = nil
        pendingDiskAction = .formatPartition(partition)
    }

    func requestRepartitionDisk() {
        guard selectedDisk != nil, !isBusy, repartitionValidationError == nil else { return }
        diskManageError = nil
        diskManageSuccess = nil
        pendingDiskAction = .repartitionDisk
    }

    func executePendingDiskAction() {
        guard let action = pendingDiskAction, let disk = selectedDisk else { return }
        pendingDiskAction = nil

        isManagingDisk = true
        diskManageError = nil
        diskManageSuccess = nil

        let allowNonRemovable = includeNonRemovableExternal
        let capturedFS = formatFileSystem
        let capturedScheme = formatScheme
        let capturedLabel = formatLabel
        let capturedSingleFS = singlePartitionFS
        let capturedSingleLabel = singlePartitionLabel
        let capturedRepartScheme = repartitionScheme
        let capturedSpecs = partitionSpecs

        switch action {
        case .eraseWholeDisk:
            diskManageProgressText = "\(disk.displayName) 전체를 \(capturedFS.shortName)(\(capturedScheme.diskutilArgument))로 포맷하는 중..."
        case .deletePartition(let part):
            diskManageProgressText = "파티션 \(part.displayTitle) (\(part.bsdName))을(를) 삭제하는 중..."
        case .formatPartition(let part):
            diskManageProgressText = "파티션 \(part.bsdName)을(를) \(capturedSingleFS.shortName)로 포맷하는 중..."
        case .repartitionDisk:
            diskManageProgressText = "\(disk.displayName)을(를) \(capturedSpecs.count)개 파티션으로 분할하는 중..."
        }

        Task { [weak self] in
            guard let self else { return }
            let sleepPreventer = SleepPreventer()
            sleepPreventer.begin(reason: "담다(damda)가 USB 디스크 파티션 작업을 수행하는 중입니다.")
            defer { sleepPreventer.end() }

            do {
                switch action {
                case .eraseWholeDisk:
                    try await DiskManager.formatDisk(
                        bsdName: disk.bsdName,
                        fileSystem: capturedFS,
                        label: capturedLabel,
                        scheme: capturedScheme,
                        allowNonRemovableExternal: allowNonRemovable
                    )
                    self.diskManageSuccess = "\(disk.displayName) 드라이브가 \(capturedFS.shortName) (\(capturedLabel))로 포맷되었습니다."

                case .deletePartition(let part):
                    try await DiskManager.deletePartition(
                        partitionBSDName: part.bsdName,
                        allowNonRemovableExternal: allowNonRemovable
                    )
                    self.diskManageSuccess = "파티션 \(part.bsdName)이(가) 삭제되어 여유 공간으로 전환되었습니다."

                case .formatPartition(let part):
                    try await DiskManager.formatPartition(
                        partitionBSDName: part.bsdName,
                        fileSystem: capturedSingleFS,
                        label: capturedSingleLabel,
                        allowNonRemovableExternal: allowNonRemovable
                    )
                    self.diskManageSuccess = "파티션 \(part.bsdName)이(가) \(capturedSingleFS.shortName) (\(capturedSingleLabel))로 포맷되었습니다."

                case .repartitionDisk:
                    try await DiskManager.repartitionDisk(
                        bsdName: disk.bsdName,
                        scheme: capturedRepartScheme,
                        specs: capturedSpecs,
                        allowNonRemovableExternal: allowNonRemovable
                    )
                    self.diskManageSuccess = "\(disk.displayName)이(가) \(capturedSpecs.count)개 파티션으로 재분할되었습니다."
                }
            } catch {
                self.diskManageError = error.localizedDescription
            }

            self.isManagingDisk = false
            self.diskManageProgressText = nil
            await self.refreshDisks()
        }
    }

    func mountPartition(_ partition: PartitionInfo) {
        guard !isBusy else { return }
        diskManageError = nil
        diskManageSuccess = nil
        isManagingDisk = true
        diskManageProgressText = "\(partition.bsdName) 파티션을 마운트하는 중..."

        Task { [weak self] in
            guard let self else { return }
            do {
                try await DiskManager.mountPartition(partitionBSDName: partition.bsdName)
                self.diskManageSuccess = "\(partition.bsdName) 파티션이 마운트되었습니다."
            } catch {
                self.diskManageError = error.localizedDescription
            }
            self.isManagingDisk = false
            self.diskManageProgressText = nil
            await self.refreshDisks()
        }
    }

    func unmountPartition(_ partition: PartitionInfo) {
        guard !isBusy else { return }
        diskManageError = nil
        diskManageSuccess = nil
        isManagingDisk = true
        diskManageProgressText = "\(partition.bsdName) 파티션을 마운트 해제하는 중..."

        Task { [weak self] in
            guard let self else { return }
            do {
                try await DiskManager.unmountPartition(partitionBSDName: partition.bsdName)
                self.diskManageSuccess = "\(partition.bsdName) 파티션이 마운트 해제되었습니다."
            } catch {
                self.diskManageError = error.localizedDescription
            }
            self.isManagingDisk = false
            self.diskManageProgressText = nil
            await self.refreshDisks()
        }
    }

    // MARK: - Multi-Partition Editor Helpers

    func addPartitionSpec() {
        guard partitionSpecs.count < 4 else { return }
        let nextIndex = partitionSpecs.count + 1
        partitionSpecs.append(PartitionSpec(name: "PART\(nextIndex)", fileSystem: .exfat, sizePercent: 20))
        balancePartitionPercents()
    }

    func removePartitionSpec(id: UUID) {
        guard partitionSpecs.count > 1 else { return }
        partitionSpecs.removeAll { $0.id == id }
        balancePartitionPercents()
    }

    func balancePartitionPercents() {
        guard !partitionSpecs.isEmpty else { return }
        let count = partitionSpecs.count
        let base = 100 / count
        let remainder = 100 % count
        for idx in partitionSpecs.indices {
            partitionSpecs[idx].sizePercent = base + (idx == count - 1 ? remainder : 0)
        }
    }
}
