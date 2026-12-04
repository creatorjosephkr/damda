import Foundation
import Testing
@testable import WinUSBCore

@Suite("DiskInfo & Safety Filter Tests")
struct DiskInfoTests {
    @Test("Filters out internal, virtual, disk image, and protected mount disks")
    func filterSelectableSafety() {
        let usb = DiskInfo(
            bsdName: "disk4",
            displayName: "SanDisk Cruzer Blade",
            mediaName: "Cruzer Blade",
            busProtocol: "USB",
            totalSize: 15_664_676_864,
            isInternal: false,
            isRemovableMedia: true,
            isEjectable: true,
            isWholeDisk: true,
            isPhysical: true,
            isDiskImage: false,
            mountedVolumeNames: ["WINDOWS11-N"],
            mountPoints: ["/Volumes/WINDOWS11-N"]
        )

        let externalSSD = DiskInfo(
            bsdName: "disk6",
            displayName: "TAMMUZ S SD",
            mediaName: "SD",
            busProtocol: "USB",
            totalSize: 1_000_204_886_016,
            isInternal: false,
            isRemovableMedia: false,
            isEjectable: true,
            isWholeDisk: true,
            isPhysical: true,
            isDiskImage: false,
            mountedVolumeNames: ["Backup"],
            mountPoints: ["/Volumes/Backup"]
        )

        let protectedExternalSSD = DiskInfo(
            bsdName: "disk8",
            displayName: "Work SSD",
            mediaName: "Work SSD",
            busProtocol: "USB",
            totalSize: 1_000_204_886_016,
            isInternal: false,
            isRemovableMedia: false,
            isEjectable: true,
            isWholeDisk: true,
            isPhysical: true,
            isDiskImage: false,
            mountedVolumeNames: ["work"],
            mountPoints: ["/Volumes/work"]
        )

        let internalSSD = DiskInfo(
            bsdName: "disk0",
            displayName: "APPLE SSD",
            mediaName: "APPLE SSD",
            busProtocol: "Apple Fabric",
            totalSize: 500_000_000_000,
            isInternal: true,
            isRemovableMedia: false,
            isEjectable: false,
            isWholeDisk: true,
            isPhysical: true,
            isDiskImage: false,
            mountedVolumeNames: ["Macintosh HD"],
            mountPoints: ["/"]
        )

        let diskImage = DiskInfo(
            bsdName: "disk9",
            displayName: "Windows ISO Image",
            mediaName: "Disk Image",
            busProtocol: "Disk Image",
            totalSize: 6_000_000_000,
            isInternal: false,
            isRemovableMedia: true,
            isEjectable: true,
            isWholeDisk: true,
            isPhysical: false,
            isDiskImage: true,
            mountedVolumeNames: ["CCCOMA_X64FRE_KO-KR_DV9"],
            mountPoints: ["/Volumes/CCCOMA_X64FRE_KO-KR_DV9"]
        )

        let all = [usb, externalSSD, protectedExternalSSD, internalSSD, diskImage]
        let protected = ["/Volumes/work/code/winusb"]

        let defaultSelectable = DiskInfo.filterSelectable(
            all,
            includeNonRemovableExternal: false,
            protectedPaths: protected
        )
        #expect(defaultSelectable.map(\.bsdName) == ["disk4"])

        let advancedSelectable = DiskInfo.filterSelectable(
            all,
            includeNonRemovableExternal: true,
            protectedPaths: protected
        )
        #expect(advancedSelectable.map(\.bsdName) == ["disk4", "disk6"])
    }

    @Test("Decodes real macOS diskutil list and info plists including APFS external container")
    func decodeDiskUtilPlists() throws {
        let listXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>AllDisksAndPartitions</key>
            <array>
                <dict>
                    <key>Content</key>
                    <string>GUID_partition_scheme</string>
                    <key>DeviceIdentifier</key>
                    <string>disk4</string>
                    <key>Partitions</key>
                    <array>
                        <dict>
                            <key>Content</key>
                            <string>Microsoft Basic Data</string>
                            <key>DeviceIdentifier</key>
                            <string>disk4s1</string>
                            <key>MountPoint</key>
                            <string>/Volumes/WINDOWS11-N</string>
                            <key>Size</key>
                            <integer>15662510080</integer>
                            <key>VolumeName</key>
                            <string>WINDOWS11-N</string>
                        </dict>
                        <dict>
                            <key>Content</key>
                            <string>EFI</string>
                            <key>DeviceIdentifier</key>
                            <string>disk4s2</string>
                            <key>Size</key>
                            <integer>209715200</integer>
                        </dict>
                    </array>
                </dict>
                <dict>
                    <key>APFSPhysicalStores</key>
                    <array>
                        <dict>
                            <key>DeviceIdentifier</key>
                            <string>disk6s2</string>
                        </dict>
                    </array>
                    <key>APFSVolumes</key>
                    <array>
                        <dict>
                            <key>DeviceIdentifier</key>
                            <string>disk7s1</string>
                            <key>MountPoint</key>
                            <string>/Volumes/work</string>
                            <key>VolumeName</key>
                            <string>work</string>
                        </dict>
                    </array>
                    <key>DeviceIdentifier</key>
                    <string>disk7</string>
                </dict>
            </array>
        </dict>
        </plist>
        """.data(using: .utf8)!

        let infoXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>BusProtocol</key>
            <string>USB</string>
            <key>DeviceIdentifier</key>
            <string>disk4</string>
            <key>Ejectable</key>
            <true/>
            <key>IORegistryEntryName</key>
            <string>SanDisk Cruzer Blade Media</string>
            <key>Internal</key>
            <false/>
            <key>MediaName</key>
            <string>Cruzer Blade</string>
            <key>Removable</key>
            <true/>
            <key>RemovableMedia</key>
            <true/>
            <key>TotalSize</key>
            <integer>15664676864</integer>
            <key>VirtualOrPhysical</key>
            <string>Physical</string>
            <key>WholeDisk</key>
            <true/>
        </dict>
        </plist>
        """.data(using: .utf8)!

        let decoder = PropertyListDecoder()
        let listPlist = try decoder.decode(DiskUtilListPlist.self, from: listXML)
        let infoPlist = try decoder.decode(DiskUtilInfoPlist.self, from: infoXML)

        #expect(listPlist.allDisksAndPartitions.count == 2)
        #expect(listPlist.allDisksAndPartitions[1].apfsVolumes?.first?.mountPoint == "/Volumes/work")

        let firstEntry = listPlist.allDisksAndPartitions[0]
        let diskInfo = infoPlist.toDiskInfo(
            partitions: firstEntry.partitions ?? [],
            partitionMapType: firstEntry.content
        )
        #expect(diskInfo.bsdName == "disk4")
        #expect(diskInfo.displayName == "SanDisk Cruzer Blade")
        #expect(diskInfo.isRemovableMedia == true)
        #expect(diskInfo.isInternal == false)
        #expect(diskInfo.isPhysical == true)
        #expect(diskInfo.mountedVolumeNames == ["WINDOWS11-N"])
        #expect(diskInfo.mountPoints == ["/Volumes/WINDOWS11-N"])
        #expect(diskInfo.partitionMapDisplayName == "GPT")
        #expect(diskInfo.partitions.count == 2)
        #expect(diskInfo.partitions[0].bsdName == "disk4s1")
        #expect(diskInfo.partitions[0].isMounted == true)
        #expect(diskInfo.partitions[0].isEFI == false)
        #expect(diskInfo.partitions[1].bsdName == "disk4s2")
        #expect(diskInfo.partitions[1].isMounted == false)
        #expect(diskInfo.partitions[1].isEFI == true)
    }
}
