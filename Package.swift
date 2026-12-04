// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WinUSBMaker",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "WinUSBMaker",
            targets: ["WinUSBMakerApp"]
        ),
        .library(
            name: "WinUSBCore",
            targets: ["WinUSBCore"]
        )
    ],
    targets: [
        .target(
            name: "WinUSBCore",
            linkerSettings: [
                .linkedFramework("DiskArbitration"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "WinUSBMakerApp",
            dependencies: ["WinUSBCore"]
        ),
        .testTarget(
            name: "WinUSBCoreTests",
            dependencies: ["WinUSBCore"]
        )
    ]
)
