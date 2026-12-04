import Foundation
import Testing
@testable import WinUSBCore

@Suite("CreationOptions FAT32 Label Tests")
struct CreationOptionsTests {
    @Test("Sanitizes lowercase, invalid characters, and >11 character labels")
    func sanitizeLabels() {
        #expect(CreationOptions.sanitizeFAT32Label("win11_usb") == "WIN11_USB")
        #expect(CreationOptions.sanitizeFAT32Label("윈도우설치 usb-2026!!") == "USB-2026")
        #expect(CreationOptions.sanitizeFAT32Label("ABCDEFGHIJKLMNO") == "ABCDEFGHIJK")
    }

    @Test("Validates FAT32 volume label constraints")
    func validateLabels() {
        #expect(CreationOptions.validateFAT32Label("WININSTALL") == nil)
        #expect(CreationOptions.validateFAT32Label("WIN11-X64_1") == nil)
        #expect(CreationOptions.validateFAT32Label("") != nil)
        #expect(CreationOptions.validateFAT32Label("TOO_LONG_LABEL") != nil)
        #expect(CreationOptions.validateFAT32Label("wininstall") != nil)
        #expect(CreationOptions.validateFAT32Label("WIN 11") != nil)
        #expect(CreationOptions.validateFAT32Label("윈도우") != nil)
    }
}
