import Foundation
import IOKit
import IOKit.storage

/// Looks up the physical USB `locationID` for a given BSD whole-disk name (e.g. `disk6`) via IOKit.
/// Identical USB flash drives plugged into different physical ports yield distinct `locationID` values.
public enum USBPortLocator {
    public static func locationID(forBSDName bsdName: String) -> String? {
        guard !bsdName.isEmpty,
              let matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName) else {
            return nil
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        guard let cfProp = IORegistryEntrySearchCFProperty(
            service,
            kIOServicePlane,
            "locationID" as CFString,
            kCFAllocatorDefault,
            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        ) else {
            return nil
        }

        if let num = cfProp as? NSNumber {
            return String(format: "0x%08X", num.uint32Value)
        }
        if let str = cfProp as? String, !str.isEmpty {
            return str
        }
        return nil
    }
}
