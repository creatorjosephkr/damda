import Foundation

/// Generates a non-destructive Windows `autounattend.xml` file for TPM/requirements & Microsoft Account bypasses.
public enum UnattendGenerator {
    /// Builds the `autounattend.xml` string for the given bypass options and target architecture,
    /// or returns `nil` if no bypass option is enabled.
    public static func generateXML(
        options: Windows11BypassOptions,
        architecture: WindowsArchitecture
    ) -> String? {
        guard options.isEnabled else { return nil }

        let archString = (architecture == .arm64) ? "arm64" : "amd64"
        var sections: [String] = []

        if options.bypassSystemRequirements {
            let labConfigCommands = [
                #"reg add "HKLM\SYSTEM\Setup\LabConfig" /v BypassTPMCheck /t REG_DWORD /d 1 /f"#,
                #"reg add "HKLM\SYSTEM\Setup\LabConfig" /v BypassSecureBootCheck /t REG_DWORD /d 1 /f"#,
                #"reg add "HKLM\SYSTEM\Setup\LabConfig" /v BypassRAMCheck /t REG_DWORD /d 1 /f"#,
                #"reg add "HKLM\SYSTEM\Setup\LabConfig" /v BypassCPUCheck /t REG_DWORD /d 1 /f"#,
                #"reg add "HKLM\SYSTEM\Setup\LabConfig" /v BypassStorageCheck /t REG_DWORD /d 1 /f"#
            ]

            let commandBlocks = labConfigCommands.enumerated().map { idx, cmd in
                """
                                <RunSynchronousCommand wcm:action="add">
                                    <Order>\(idx + 1)</Order>
                                    <Path>\(cmd)</Path>
                                </RunSynchronousCommand>
                """
            }.joined(separator: "\n")

            sections.append("""
                <settings pass="windowsPE">
                    <component name="Microsoft-Windows-Setup" processorArchitecture="\(archString)" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                        <RunSynchronous>
            \(commandBlocks)
                        </RunSynchronous>
                    </component>
                </settings>
            """)
        }

        if options.bypassMicrosoftAccount {
            sections.append("""
                <settings pass="specialize">
                    <component name="Microsoft-Windows-Deployment" processorArchitecture="\(archString)" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                        <RunSynchronous>
                            <RunSynchronousCommand wcm:action="add">
                                <Order>1</Order>
                                <Path>reg add "HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f</Path>
                            </RunSynchronousCommand>
                        </RunSynchronous>
                    </component>
                </settings>
            """)
        }

        if options.bypassMicrosoftAccount || options.skipPrivacyQuestions {
            var oobeEntries: [String] = []
            if options.bypassMicrosoftAccount {
                oobeEntries.append("                <HideOnlineAccountScreens>true</HideOnlineAccountScreens>")
                oobeEntries.append("                <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>")
            }
            if options.skipPrivacyQuestions {
                oobeEntries.append("                <ProtectYourPC>3</ProtectYourPC>")
            }

            sections.append("""
                <settings pass="oobeSystem">
                    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="\(archString)" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                        <OOBE>
            \(oobeEntries.joined(separator: "\n"))
                        </OOBE>
                    </component>
                </settings>
            """)
        }

        return """
        <?xml version="1.0" encoding="utf-8"?>
        <unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
        \(sections.joined(separator: "\n"))
        </unattend>
        """
    }

    /// Writes `autounattend.xml` to the USB root directory if at least one bypass option is enabled.
    @discardableResult
    public static func writeIfNeeded(
        to usbRootURL: URL,
        options: Windows11BypassOptions,
        architecture: WindowsArchitecture
    ) throws -> URL? {
        guard let xml = generateXML(options: options, architecture: architecture) else {
            return nil
        }
        guard let data = xml.data(using: .utf8) else {
            throw WinUSBError.fileCopyFailed("autounattend.xml UTF-8 인코딩에 실패했습니다.")
        }
        let destURL = usbRootURL.appendingPathComponent("autounattend.xml", isDirectory: false)
        try data.write(to: destURL, options: .atomic)
        return destURL
    }
}
