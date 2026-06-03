// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "WritingPolish",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "WritingPolish", targets: ["WritingPolish"])
    ],
    targets: [
        .executableTarget(
            name: "WritingPolish",
            path: "Sources/WritingPolish"
        )
    ]
)
