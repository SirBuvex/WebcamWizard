// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "LumixPTP",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LumixPTP", targets: ["LumixPTP"]),
        .executable(name: "lumix-probe", targets: ["lumix-probe"]),
    ],
    targets: [
        .target(name: "LumixPTP"),
        .executableTarget(name: "lumix-probe", dependencies: ["LumixPTP"]),
        .testTarget(name: "LumixPTPTests", dependencies: ["LumixPTP"]),
    ]
)
