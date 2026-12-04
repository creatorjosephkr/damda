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
        let callback: @convention(c) (DADisk, UnsafeMutableRawPointer?) -> Void = { _, ctx in
            guard let ctx else { return }
            let watcher = Unmanaged<DiskWatcher>.fromOpaque(ctx).takeUnretainedValue()
            watcher.scheduleNotification()
        }
        let changedCallback: @convention(c) (DADisk, CFArray, UnsafeMutableRawPointer?) -> Void = { _, _, ctx in
            guard let ctx else { return }
            let watcher = Unmanaged<DiskWatcher>.fromOpaque(ctx).takeUnretainedValue()
            watcher.scheduleNotification()
        }

        DARegisterDiskAppearedCallback(newSession, nil, callback, context)
        DARegisterDiskDisappearedCallback(newSession, nil, callback, context)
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

    private func scheduleNotification() {
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stillRunning = self.isRunning
            self.lock.unlock()
            if stillRunning {
                self.onChange()
            }
        }

        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }
        debounceWorkItem?.cancel()
        debounceWorkItem = workItem
        lock.unlock()

        queue.asyncAfter(deadline: .now() + 0.3, execute: workItem)
    }
}
