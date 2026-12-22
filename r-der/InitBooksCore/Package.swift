// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "InitBooksCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "InitBooksCore",
            targets: ["InitBooksCore"]
        )
    ],
    targets: [
        .target(
            name: "InitBooksCore",
            path: "Sources/InitBooksCore"
        ),
        .testTarget(
            name: "InitBooksCoreTests",
            dependencies: ["InitBooksCore"],
            path: "Tests/InitBooksCoreTests"
        )
    ]
)
