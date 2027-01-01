@preconcurrency import DiskArbitration
import Foundation

/// Watches external disk attach, detach, and mount changes via `DiskArbitration`.
public final class DiskWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.winusbmaker.diskwatcher", qos: .utility)
    private let lock = NSLock()
    private var session: DASession?
    private var debounceWorkItem: DispatchWorkItem?
    private var isRunning = false
    private let onChange: @Sendable () -> Void

    public init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    public func start() {
        lock.lock()
        guard !isRunning else {
            lock.unlock()
            return
        }
        isRunning = true
        lock.unlock()

        guard let newSession = DASessionCreate(kCFAllocatorDefault) else { return }

        let context = Unmanaged.passUnretained(self).toOpaque()
        let appearedCallback: @convention(c) (DADisk, UnsafeMutableRawPointer?) -> Void = { _, ctx in
            guard let ctx else { return }
            let watcher = Unmanaged<DiskWatcher>.fromOpaque(ctx).takeUnretainedValue()
            watcher.scheduleNotification(immediate: true)
        }
        let changedCallback: @convention(c) (DADisk, CFArray, UnsafeMutableRawPointer?) -> Void = { _, _, ctx in
            guard let ctx else { return }
            let watcher = Unmanaged<DiskWatcher>.fromOpaque(ctx).takeUnretainedValue()
            watcher.scheduleNotification(immediate: false)
        }

        DARegisterDiskAppearedCallback(newSession, nil, appearedCallback, context)
        DARegisterDiskDisappearedCallback(newSession, nil, appearedCallback, context)
        DARegisterDiskDescriptionChangedCallback(newSession, nil, nil, changedCallback, context)
        DASessionSetDispatchQueue(newSession, queue)

        lock.lock()
        if isRunning {
            session = newSession
            lock.unlock()
        } else {
            lock.unlock()
            DASessionSetDispatchQueue(newSession, nil)
        }
    }

    public func stop() {
        lock.lock()
        isRunning = false
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        let sessionToStop = session
        session = nil
        lock.unlock()

        if let sessionToStop {
            DASessionSetDispatchQueue(sessionToStop, nil)
        }
    }

    private func scheduleNotification(immediate: Bool) {
        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }
        // For appear/disappear events, avoid starving an already-scheduled refresh.
        if immediate, debounceWorkItem != nil {
            lock.unlock()
            return
        }
        let delay: TimeInterval = immediate ? 0.1 : 0.35
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stillRunning = self.isRunning
            self.debounceWorkItem = nil
            self.lock.unlock()
            if stillRunning {
                self.onChange()
            }
        }
        debounceWorkItem = workItem
        lock.unlock()

        queue.asyncAfter(deadline: .now() + delay, execute: workItem)
    }
}
