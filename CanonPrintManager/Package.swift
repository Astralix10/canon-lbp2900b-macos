// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "CanonPrintManager",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CanonPrint", targets: ["CanonPrint"])],
    targets: [
        .target(name: "PrinterBridge", linkerSettings: [.linkedLibrary("cups"), .linkedFramework("IOKit")]),
        .target(name: "PrintCore", dependencies: ["PrinterBridge"]),
        .executableTarget(name: "CanonPrint", dependencies: ["PrintCore"]),
        .testTarget(name: "PrintCoreTests", dependencies: ["PrintCore"])
    ]
)
