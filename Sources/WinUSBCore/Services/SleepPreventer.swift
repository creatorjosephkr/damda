import Foundation
import IOKit.pwr_mgt

/// Prevents macOS idle system sleep while long disk formatting/copying operations are active.
public final class SleepPreventer: @unchecked Sendable {
    private var assertionID: IOPMAssertionID = 0
    private var isActive = false
    private let lock = NSLock()

    public init() {}

    deinit {
        end()
    }

    public func begin(reason: String) {
        lock.lock()
        defer { lock.unlock() }
        guard !isActive else { return }

        var newID: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &newID
        )
        if status == kIOReturnSuccess {
            assertionID = newID
            isActive = true
        }
    }

    public func end() {
        lock.lock()
        defer { lock.unlock() }
        guard isActive else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
        isActive = false
    }
}
