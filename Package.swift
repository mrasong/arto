// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "Arto",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Arto", targets: ["Arto"])
    ],
    targets: [
        .executableTarget(
            name: "Arto",
            path: "Sources/Arto"
        ),
        .testTarget(
            name: "ArtoTests",
            dependencies: ["Arto"],
            path: "Tests/ArtoTests"
        )
    ]
)
