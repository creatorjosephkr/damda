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
    var availableUpdate: GitHubReleaseInfo?
    var showUpdateSheet = false
    var updateCheckMessage: String?
    var showUpdateCheckAlert = false
    private var isCheckingUpdates = false
    private let isoDownloadWindowController = ISODownloadWindowController()

    func openISODownloadWindow() {
        isoDownloadWindowController.show(viewModel: self)
    }

    // ISO state
    var selectedISO: WindowsISOInfo?
    var isInspectingISO = false
    var isoError: String?

    struct DiskCreationJob: Identifiable, Equatable {
        let disk: DiskInfo
        var progress: CreationProgress
        var isFinished: Bool = false
        var isEjecting: Bool = false
        var isEjected: Bool = false
        var isInsufficientCapacity: Bool = false
        var errorMessage: String?
        var statusMessage: String?

        var id: String { disk.bsdName }
        var isCompleted: Bool { isFinished && errorMessage == nil && !isInsufficientCapacity }
        var hasError: Bool { errorMessage != nil && !isInsufficientCapacity }
        var canEject: Bool { isCompleted || isInsufficientCapacity }
        var isRunning: Bool { !isFinished }
    }

    // Disk state
    var availableDisks: [DiskInfo] = []
    var selectedDiskIDs: Set<String> = []
    var selectedDiskID: String? {
        get {
            availableDisks.first { selectedDiskIDs.contains($0.bsdName) }?.bsdName
        }
        set {
            if let newValue {
                selectedDiskIDs = [newValue]
            } else {
                selectedDiskIDs.removeAll()
            }
        }
    }
    var includeNonRemovableExternal = false {
        didSet {
            if oldValue != includeNonRemovableExternal {
                Task { await refreshDisks() }
            }
        }
    }
    var isLoadingDisks = false
    var ejectingDiskIDs: Set<String> = []
    var diskError: String?
    var hotPlugNotice: String?
    var portLabels: [String: String] = (UserDefaults.standard.dictionary(forKey: "damda.usbPortLabels") as? [String: String]) ?? [:]

    func portLabel(for disk: DiskInfo) -> String? {
        guard let locationID = disk.usbLocationID else { return nil }
        let value = portLabels[locationID]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    func setPortLabel(_ rawLabel: String, for disk: DiskInfo) {
        guard let locationID = disk.usbLocationID else { return }
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            portLabels.removeValue(forKey: locationID)
        } else {
            portLabels[locationID] = String(trimmed.prefix(16))
        }
        UserDefaults.standard.set(portLabels, forKey: "damda.usbPortLabels")
    }

    func diskTitleWithPortLabel(_ disk: DiskInfo) -> String {
        if let label = portLabel(for: disk) {
            return "[\(label)] \(disk.displayName)"
        }
        return disk.displayName
    }

    // Windows USB Creation options & state
    var options = CreationOptions()
    var wimlibURL: URL?
    var wimlibVersion: String?
    var hasCheckedWimlib = false

    var isCreating = false
    var autoStartNewUSBs = true
    var progress: CreationProgress?
    var diskJobs: [DiskCreationJob] = []
    var lastCreatedDiskBSDName: String?
    var didEjectCompletedDisk = false
    var isEjectingCompletedDisk = false
    var lastError: String?
    var statusMessage: String?
    var showEraseConfirmation = false

    private var activeCreationSession: USBCreationSession?
    private var diskTasks: [String: Task<Void, Never>] = [:]
    private var sessionHandledDiskIDs: Set<String> = []
    private var isPreparingSession = false
    private var needsAnotherDiskRefresh = false
    var pendingNewDiskQueue: [DiskInfo] = []
    var currentPendingNewDisk: DiskInfo? { pendingNewDiskQueue.first }
    var showNewDiskConfirmation: Bool {
        get { !pendingNewDiskQueue.isEmpty }
        set {
            if !newValue, !pendingNewDiskQueue.isEmpty {
                skipPendingNewDisk()
            }
        }
    }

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

    var selectedDisks: [DiskInfo] {
        availableDisks.filter { selectedDiskIDs.contains($0.bsdName) }
    }

    var selectedDisk: DiskInfo? {
        selectedDisks.first
    }

    var isMultiDiskMode: Bool {
        diskJobs.count > 1
    }

    var completedJobCount: Int {
        diskJobs.filter { $0.isCompleted }.count
    }

    var finishedJobCount: Int {
        diskJobs.filter { $0.isFinished }.count
    }

    var hasAnyCompletedDisk: Bool {
        diskJobs.contains { $0.isCompleted }
    }

    var allCompletedDisksEjected: Bool {
        let completed = diskJobs.filter { $0.isCompleted }
        return !completed.isEmpty && completed.allSatisfy { $0.isEjected }
    }

    var overallProgressFraction: Double {
        let buildable = diskJobs.filter { !$0.isInsufficientCapacity }
        guard !buildable.isEmpty else { return progress?.overallFraction ?? 0 }
        let sum = buildable.reduce(0.0) { $0 + $1.progress.overallFraction }
        return sum / Double(buildable.count)
    }

    func toggleDiskSelection(_ bsdName: String) {
        guard !isBusy else { return }
        if selectedDiskIDs.contains(bsdName) {
            selectedDiskIDs.remove(bsdName)
        } else {
            selectedDiskIDs.insert(bsdName)
        }
    }

    func selectAllDisks() {
        guard !isBusy else { return }
        selectedDiskIDs = Set(availableDisks.map(\.bsdName))
    }

    func clearDiskSelection() {
        guard !isBusy else { return }
        selectedDiskIDs.removeAll()
    }

    func isCapacitySufficient(for disk: DiskInfo) -> Bool {
        guard let iso = selectedISO else { return true }
        let margin: UInt64 = 128 * 1024 * 1024
        return disk.totalSize >= iso.totalContentSize + margin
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
        guard !selectedDisks.isEmpty else { return true }
        return selectedDisks.allSatisfy { isCapacitySufficient(for: $0) }
    }

    var missingWimlibBlocksCreation: Bool {
        (selectedISO?.needsWIMSplit ?? false) && wimlibURL == nil
    }

    var canAdvanceFromStep1: Bool {
        selectedISO != nil && !isInspectingISO && !missingWimlibBlocksCreation
    }

    var canAdvanceFromStep2: Bool {
        !selectedDisks.isEmpty && isDiskCapacitySufficient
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
            && !selectedDisks.isEmpty
            && !isInspectingISO
            && !isBusy
            && labelValidationError == nil
            && isDiskCapacitySufficient
            && !missingWimlibBlocksCreation
    }

    var isCompleted: Bool {
        if !diskJobs.isEmpty {
            return !isCreating && diskJobs.contains { $0.isCompleted }
        }
        return progress?.stage == .completed && !isCreating && lastError == nil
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
        diskJobs = []
        lastError = nil
        statusMessage = nil
        hotPlugNotice = nil
        didEjectCompletedDisk = false
        isEjectingCompletedDisk = false
        currentStep = .reviewAndStart
    }

    func resetWizardToStart() {
        guard !isCreating else { return }
        progress = nil
        diskJobs = []
        lastError = nil
        statusMessage = nil
        hotPlugNotice = nil
        lastCreatedDiskBSDName = nil
        didEjectCompletedDisk = false
        isEjectingCompletedDisk = false
        currentStep = .selectISO
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true

        checkWimlib()
        Task {
            await cleanupStaleISOMounts()
            await refreshDisks()
        }
        Task {
            await checkForUpdates(manual: false)
        }

        let watcher = DiskWatcher { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isManagingDisk else { return }
                await self.refreshDisks()
            }
        }
        watcher.start()
        diskWatcher = watcher
    }

    func checkForUpdates(manual: Bool) async {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }

        do {
            let latest = try await GitHubUpdateChecker.fetchLatestRelease()
            let current = GitHubUpdateChecker.currentAppVersion()
            if GitHubUpdateChecker.isNewerVersion(latest.version, than: current) {
                availableUpdate = latest
                showUpdateSheet = true
            } else if manual {
                updateCheckMessage = "현재 최신 버전(v\(current))을 사용 중입니다."
                showUpdateCheckAlert = true
            }
        } catch {
            if manual {
                updateCheckMessage = "업데이트 확인 중 오류가 발생했습니다.\n잠시 후 다시 시도해 주세요."
                showUpdateCheckAlert = true
            }
        }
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
        hotPlugNotice = nil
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
        if isLoadingDisks {
            needsAnotherDiskRefresh = true
            return
        }
        isLoadingDisks = true
        diskError = nil
        defer {
            isLoadingDisks = false
            if needsAnotherDiskRefresh {
                needsAnotherDiskRefresh = false
                Task { await refreshDisks() }
            }
        }

        do {
            let disks = try await DiskManager.listExternalDisks(
                includeNonRemovableExternal: includeNonRemovableExternal
            )
            availableDisks = disks
            let validIDs = Set(disks.map(\.bsdName))
            let keptIDs = selectedDiskIDs.intersection(validIDs)
            if !keptIDs.isEmpty {
                selectedDiskIDs = keptIDs
            } else if let first = disks.first {
                selectedDiskIDs = [first.bsdName]
            } else {
                selectedDiskIDs = []
            }

            if isCreating {
                // Allow re-detecting a port once the previously handled USB is physically unplugged.
                let runningIDs = Set(diskTasks.keys)
                let stillPresentOrRunning = validIDs.union(runningIDs)
                sessionHandledDiskIDs = sessionHandledDiskIDs.intersection(stillPresentOrRunning)
                pendingNewDiskQueue.removeAll { !validIDs.contains($0.bsdName) }

                if autoStartNewUSBs, activeCreationSession != nil {
                    enqueueNewlyConnectedUSBs(from: disks)
                }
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
        hotPlugNotice = nil
        showEraseConfirmation = true
    }

    func confirmAndStartCreation() {
        let targets = selectedDisks
        guard let iso = selectedISO, !targets.isEmpty else { return }
        showEraseConfirmation = false
        currentStep = .creating
        isCreating = true
        isPreparingSession = true
        lastError = nil
        statusMessage = nil
        hotPlugNotice = nil
        lastCreatedDiskBSDName = nil
        didEjectCompletedDisk = false
        isEjectingCompletedDisk = false
        sessionHandledDiskIDs = Set(targets.map(\.bsdName))
        diskTasks.removeAll()

        let initialProgress = CreationProgress(
            stage: .preparing,
            overallFraction: 0.0,
            stageFraction: 0.0,
            bytesWritten: 0,
            totalBytes: iso.totalContentSize,
            detailMessage: "작업을 초기화하는 중..."
        )
        progress = initialProgress
        diskJobs = targets.map { DiskCreationJob(disk: $0, progress: initialProgress) }

        let capturedOptions = options
        let capturedWimlib = wimlibURL
        let allowNonRemovable = includeNonRemovableExternal
        let shouldPreSplit = iso.needsWIMSplit && (targets.count > 1 || autoStartNewUSBs)

        creationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let session = try await USBCreationSession.prepare(
                    isoInfo: iso,
                    options: capturedOptions,
                    wimlibURL: capturedWimlib,
                    allowNonRemovableExternal: allowNonRemovable,
                    prepareSharedSplit: shouldPreSplit
                ) { [weak self] fraction, message in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        for idx in self.diskJobs.indices where !self.diskJobs[idx].isFinished {
                            self.diskJobs[idx].progress = CreationProgress(
                                stage: fraction >= 0.04 ? .splittingWIM : .mountingISO,
                                overallFraction: fraction,
                                stageFraction: fraction,
                                bytesWritten: 0,
                                totalBytes: iso.totalContentSize,
                                detailMessage: message
                            )
                        }
                        self.progress = self.diskJobs.first?.progress
                    }
                }

                self.activeCreationSession = session
                self.isPreparingSession = false

                for disk in targets {
                    self.launchDiskJob(disk: disk, session: session)
                }

                // Also pick up any new removable USB that was plugged in during session preparation.
                if self.autoStartNewUSBs {
                    await self.refreshDisks()
                }
            } catch is CancellationError {
                self.isPreparingSession = false
                self.lastError = WinUSBError.cancelled.localizedDescription
                for idx in self.diskJobs.indices where !self.diskJobs[idx].isFinished {
                    self.diskJobs[idx].isFinished = true
                    self.diskJobs[idx].errorMessage = WinUSBError.cancelled.localizedDescription
                }
                self.isCreating = false
                self.creationTask = nil
                await self.refreshDisks()
            } catch let error as WinUSBError {
                self.isPreparingSession = false
                self.lastError = error.localizedDescription
                for idx in self.diskJobs.indices where !self.diskJobs[idx].isFinished {
                    self.diskJobs[idx].isFinished = true
                    self.diskJobs[idx].errorMessage = error.localizedDescription
                }
                self.isCreating = false
                self.creationTask = nil
                await self.refreshDisks()
            } catch {
                self.isPreparingSession = false
                self.lastError = error.localizedDescription
                for idx in self.diskJobs.indices where !self.diskJobs[idx].isFinished {
                    self.diskJobs[idx].isFinished = true
                    self.diskJobs[idx].errorMessage = error.localizedDescription
                }
                self.isCreating = false
                self.creationTask = nil
                await self.refreshDisks()
            }
        }
    }

    private func enqueueNewlyConnectedUSBs(from disks: [DiskInfo]) {
        guard activeCreationSession != nil, isCreating, autoStartNewUSBs else { return }
        let queuedIDs = Set(pendingNewDiskQueue.map(\.bsdName))
        let runningIDs = Set(diskTasks.keys)

        for disk in disks {
            guard !disk.isExternalSSDLike else { continue }
            guard !sessionHandledDiskIDs.contains(disk.bsdName) else { continue }
            guard !runningIDs.contains(disk.bsdName) else { continue }
            guard !queuedIDs.contains(disk.bsdName) else { continue }

            if !isCapacitySufficient(for: disk) {
                sessionHandledDiskIDs.insert(disk.bsdName)
                let isoSizeText = selectedISO?.formattedContentSize ?? "-"
                let totalBytes = max(selectedISO?.totalContentSize ?? 1, 1)
                let job = DiskCreationJob(
                    disk: disk,
                    progress: CreationProgress(
                        stage: .preparing,
                        overallFraction: 0.0,
                        stageFraction: 0.0,
                        bytesWritten: 0,
                        totalBytes: totalBytes,
                        detailMessage: "용량이 작아 제작할 수 없습니다 (USB \(disk.formattedSize) < 필요 \(isoSizeText)). 안전하게 추출하세요."
                    ),
                    isFinished: true,
                    isInsufficientCapacity: true,
                    statusMessage: "용량이 작아 제작할 수 없습니다 (USB \(disk.formattedSize) < 필요 \(isoSizeText))."
                )
                if let existingIdx = diskJobs.firstIndex(where: { $0.disk.bsdName == disk.bsdName }) {
                    diskJobs[existingIdx] = job
                } else {
                    diskJobs.append(job)
                }
                hotPlugNotice = nil
                continue
            }

            // Hold this disk in the confirmation queue so the user always decides before erasing.
            pendingNewDiskQueue.append(disk)
        }
    }

    func confirmPendingNewDisk() {
        guard !pendingNewDiskQueue.isEmpty else { return }
        let disk = pendingNewDiskQueue.removeFirst()
        guard let session = activeCreationSession, isCreating else { return }

        sessionHandledDiskIDs.insert(disk.bsdName)
        let totalBytes = max(selectedISO?.totalContentSize ?? 1, 1)
        let job = DiskCreationJob(
            disk: disk,
            progress: CreationProgress(
                stage: .preparing,
                overallFraction: 0.0,
                stageFraction: 0.0,
                bytesWritten: 0,
                totalBytes: totalBytes,
                detailMessage: "제작을 시작하는 중..."
            )
        )
        if let existingIdx = diskJobs.firstIndex(where: { $0.disk.bsdName == disk.bsdName }) {
            diskJobs[existingIdx] = job
        } else {
            diskJobs.append(job)
        }
        launchDiskJob(disk: disk, session: session)
    }

    func skipPendingNewDisk() {
        guard !pendingNewDiskQueue.isEmpty else { return }
        let disk = pendingNewDiskQueue.removeFirst()
        sessionHandledDiskIDs.insert(disk.bsdName)
    }

    private func launchDiskJob(disk: DiskInfo, session: USBCreationSession) {
        let bsdName = disk.bsdName
        let handleProgress: @Sendable (CreationProgress) -> Void = { [weak self] snapshot in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let idx = self.diskJobs.firstIndex(where: { $0.disk.bsdName == bsdName }) {
                    self.diskJobs[idx].progress = snapshot
                }
                if self.diskJobs.count == 1 {
                    self.progress = snapshot
                } else {
                    self.progress = CreationProgress(
                        stage: snapshot.stage,
                        overallFraction: self.overallProgressFraction,
                        stageFraction: snapshot.stageFraction,
                        bytesWritten: snapshot.bytesWritten,
                        totalBytes: snapshot.totalBytes,
                        detailMessage: "완료 \(self.completedJobCount) / \(self.diskJobs.count)"
                    )
                }
            }
        }
        let handleFinish: @Sendable (Error?) -> Void = { [weak self] capturedError in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let capturedError {
                    let message: String
                    if capturedError is CancellationError {
                        message = WinUSBError.cancelled.localizedDescription
                    } else if let winErr = capturedError as? WinUSBError {
                        message = winErr.localizedDescription
                    } else {
                        message = capturedError.localizedDescription
                    }
                    if let idx = self.diskJobs.firstIndex(where: { $0.disk.bsdName == bsdName }) {
                        self.diskJobs[idx].isFinished = true
                        self.diskJobs[idx].errorMessage = message
                    }
                    if self.diskJobs.count == 1 {
                        self.lastError = message
                    }
                } else {
                    if let idx = self.diskJobs.firstIndex(where: { $0.disk.bsdName == bsdName }) {
                        self.diskJobs[idx].isFinished = true
                        self.diskJobs[idx].statusMessage = "완료되었습니다. 안전 추출할 수 있습니다."
                    }
                    self.lastCreatedDiskBSDName = bsdName
                }

                self.diskTasks.removeValue(forKey: bsdName)
                await self.finishSessionIfIdle()
            }
        }

        let task = Task.detached(priority: .userInitiated) {
            do {
                try await session.writeDisk(disk, onProgress: handleProgress)
                handleFinish(nil)
            } catch {
                handleFinish(error)
            }
        }
        diskTasks[bsdName] = task
    }

    private func finishSessionIfIdle() async {
        guard diskTasks.isEmpty, !isPreparingSession else { return }
        pendingNewDiskQueue.removeAll()
        if let session = activeCreationSession {
            activeCreationSession = nil
            await session.close()
        }
        isCreating = false
        creationTask = nil
        await refreshDisks()
    }

    var pendingCancelJob: DiskCreationJob?
    var showCancelJobConfirmation: Bool {
        get { pendingCancelJob != nil }
        set {
            if !newValue {
                pendingCancelJob = nil
            }
        }
    }

    func requestCancelDiskJob(_ job: DiskCreationJob) {
        pendingCancelJob = job
    }

    func confirmCancelDiskJob() {
        guard let job = pendingCancelJob else { return }
        pendingCancelJob = nil
        cancelDiskJob(bsdName: job.disk.bsdName)
    }

    func cancelDiskJob(bsdName: String) {
        diskTasks[bsdName]?.cancel()
    }

    func cancelCreation() {
        pendingNewDiskQueue.removeAll()
        creationTask?.cancel()
        for task in diskTasks.values {
            task.cancel()
        }
    }

    func cleanupForTermination() async {
        cancelCreation()
        if let session = activeCreationSession {
            activeCreationSession = nil
            await session.close()
        }
        await cleanupStaleISOMounts()
        isCreating = false
        creationTask = nil
    }

    /// Force-detaches any leftover ISO mounts created by previous sessions under `winusb-iso-*`
    /// and removes orphaned temporary `winusb-iso-*` / `damda-swm-*` directories.
    func cleanupStaleISOMounts() async {
        let infoResult = try? await CommandRunner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/hdiutil"),
            arguments: ["info"]
        )
        if let infoText = infoResult?.stdoutString {
            var currentDisk: String?
            for rawLine in infoText.split(whereSeparator: \.isNewline) {
                let line = String(rawLine)
                if line.hasPrefix("=====") {
                    currentDisk = nil
                    continue
                }
                if line.hasPrefix("/dev/disk") && line.contains("/winusb-iso-") {
                    if let disk = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).first {
                        currentDisk = String(disk)
                    }
                    if let diskToDetach = currentDisk {
                        _ = try? await CommandRunner.run(
                            executableURL: URL(fileURLWithPath: "/usr/bin/hdiutil"),
                            arguments: ["detach", diskToDetach, "-force"]
                        )
                        currentDisk = nil
                    }
                }
            }
        }

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        if let items = try? fm.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil) {
            for item in items {
                let name = item.lastPathComponent
                if name.hasPrefix("winusb-iso-") || name.hasPrefix("damda-swm-") {
                    try? fm.removeItem(at: item)
                }
            }
        }
    }

    func ejectDisk(bsdName: String) {
        guard let idx = diskJobs.firstIndex(where: { $0.disk.bsdName == bsdName }),
              diskJobs[idx].canEject,
              !diskJobs[idx].isEjected,
              !diskJobs[idx].isEjecting else { return }

        diskJobs[idx].isEjecting = true
        Task { [weak self] in
            guard let self else { return }
            do {
                try await DiskManager.ejectDisk(bsdName: bsdName)
                if let currentIdx = self.diskJobs.firstIndex(where: { $0.disk.bsdName == bsdName }) {
                    self.diskJobs[currentIdx].isEjecting = false
                    self.diskJobs[currentIdx].isEjected = true
                    self.diskJobs[currentIdx].statusMessage = "안전하게 추출되었습니다. USB를 분리해도 됩니다."
                }
                if self.diskJobs.count == 1 {
                    self.didEjectCompletedDisk = true
                    self.statusMessage = "\(bsdName) 드라이브가 안전하게 추출되었습니다. 이제 USB를 분리해도 됩니다."
                }
                if !self.isCreating {
                    await self.refreshDisks()
                }
            } catch {
                if let currentIdx = self.diskJobs.firstIndex(where: { $0.disk.bsdName == bsdName }) {
                    self.diskJobs[currentIdx].isEjecting = false
                    self.diskJobs[currentIdx].statusMessage = "추출 실패: \(error.localizedDescription)"
                }
                if self.diskJobs.count == 1 {
                    self.lastError = error.localizedDescription
                }
            }
        }
    }

    func ejectAllCompletedDisks() {
        for job in diskJobs where job.isCompleted && !job.isEjected && !job.isEjecting {
            ejectDisk(bsdName: job.disk.bsdName)
        }
    }

    func ejectCompletedDisk() {
        if diskJobs.count > 1 {
            ejectAllCompletedDisks()
            return
        }
        if let single = diskJobs.first {
            ejectDisk(bsdName: single.disk.bsdName)
            return
        }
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

    func ejectDiskFromSelection(_ disk: DiskInfo) {
        guard !isBusy, !ejectingDiskIDs.contains(disk.bsdName) else { return }
        diskError = nil
        ejectingDiskIDs.insert(disk.bsdName)
        Task { [weak self] in
            guard let self else { return }
            defer { self.ejectingDiskIDs.remove(disk.bsdName) }
            do {
                try await DiskManager.ejectDisk(bsdName: disk.bsdName)
                self.selectedDiskIDs.remove(disk.bsdName)
                await self.refreshDisks()
            } catch {
                self.diskError = "\(disk.displayName) 추출 실패: \(error.localizedDescription)"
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
        diskJobs = []
        lastError = nil
        statusMessage = nil
        hotPlugNotice = nil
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
