import Foundation
import Testing
@testable import WinUSBCore

@Suite("UnattendGenerator Tests")
struct UnattendGeneratorTests {
    @Test("Returns nil when no bypass option is enabled")
    func disabledReturnsNil() {
        let options = Windows11BypassOptions()
        #expect(!options.isEnabled)
        #expect(options.activeSummaryTags.isEmpty)
        #expect(UnattendGenerator.generateXML(options: options, architecture: .x64) == nil)
    }

    @Test("Generates valid windowsPE LabConfig XML when only system requirement bypass is enabled")
    func systemRequirementBypassOnly() throws {
        let options = Windows11BypassOptions(bypassSystemRequirements: true)
        let xml = try #require(UnattendGenerator.generateXML(options: options, architecture: .x64))

        // Ensure well-formed XML via Foundation XMLDocument
        let doc = try XMLDocument(xmlString: xml, options: [])
        #expect(doc.rootElement()?.name == "unattend")

        #expect(xml.contains(#"processorArchitecture="amd64""#))
        #expect(xml.contains(#"<settings pass="windowsPE">"#))
        #expect(xml.contains("BypassTPMCheck"))
        #expect(xml.contains("BypassSecureBootCheck"))
        #expect(xml.contains("BypassRAMCheck"))
        #expect(xml.contains("BypassCPUCheck"))
        #expect(xml.contains("BypassStorageCheck"))

        #expect(!xml.contains(#"<settings pass="specialize">"#))
        #expect(!xml.contains(#"<settings pass="oobeSystem">"#))
        #expect(!xml.contains("<UserData>"))
        #expect(!xml.contains("<ImageInstall>"))
    }

    @Test("Generates valid arm64 specialize and oobeSystem XML when only Microsoft Account bypass is enabled")
    func microsoftAccountBypassArm64() throws {
        let options = Windows11BypassOptions(bypassMicrosoftAccount: true)
        let xml = try #require(UnattendGenerator.generateXML(options: options, architecture: .arm64))

        let doc = try XMLDocument(xmlString: xml, options: [])
        #expect(doc.rootElement()?.name == "unattend")

        #expect(xml.contains(#"processorArchitecture="arm64""#))
        #expect(!xml.contains(#"<settings pass="windowsPE">"#))
        #expect(xml.contains(#"<settings pass="specialize">"#))
        #expect(xml.contains("BypassNRO"))
        #expect(xml.contains(#"<settings pass="oobeSystem">"#))
        #expect(xml.contains("<HideOnlineAccountScreens>true</HideOnlineAccountScreens>"))
        #expect(xml.contains("<HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>"))
        #expect(!xml.contains("<ProtectYourPC>"))
    }

    @Test("Generates all passes and ProtectYourPC when all options are enabled")
    func allOptionsEnabled() throws {
        let options = Windows11BypassOptions(
            bypassSystemRequirements: true,
            bypassMicrosoftAccount: true,
            skipPrivacyQuestions: true
        )
        #expect(options.activeSummaryTags == ["TPM·요구사항 우회", "로컬 계정 허용", "개인정보 질문 건너뛰기"])

        let xml = try #require(UnattendGenerator.generateXML(options: options, architecture: .x64))
        let doc = try XMLDocument(xmlString: xml, options: [])
        #expect(doc.rootElement()?.name == "unattend")

        #expect(xml.contains(#"<settings pass="windowsPE">"#))
        #expect(xml.contains(#"<settings pass="specialize">"#))
        #expect(xml.contains(#"<settings pass="oobeSystem">"#))
        #expect(xml.contains("<ProtectYourPC>3</ProtectYourPC>"))
    }

    @Test("Writes autounattend.xml to temp directory only when enabled")
    func writeIfNeeded() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("winusb-unattend-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let targetFile = tempDir.appendingPathComponent("autounattend.xml")

        let noneWritten = try UnattendGenerator.writeIfNeeded(
            to: tempDir,
            options: Windows11BypassOptions(),
            architecture: .x64
        )
        #expect(noneWritten == nil)
        #expect(!FileManager.default.fileExists(atPath: targetFile.path))

        let writtenURL = try UnattendGenerator.writeIfNeeded(
            to: tempDir,
            options: Windows11BypassOptions(bypassSystemRequirements: true, bypassMicrosoftAccount: true),
            architecture: .x64
        )
        #expect(writtenURL == targetFile)
        #expect(FileManager.default.fileExists(atPath: targetFile.path))

        let data = try Data(contentsOf: targetFile)
        // Verify UTF-8 without BOM
        #expect(!data.starts(with: [0xEF, 0xBB, 0xBF]))
        let parsed = try XMLDocument(data: data, options: [])
        #expect(parsed.rootElement()?.name == "unattend")
    }
}
