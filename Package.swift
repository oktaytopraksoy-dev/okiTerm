// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "okiTerm",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.99.6"),
    ],
    targets: [
        // greg's eye renderer (Swift port of github.com/zak799/greg).
        .target(name: "GregKit"),
        .executableTarget(name: "okiTerm", dependencies: ["SwiftTerm", "GregKit"]),
    ],
    swiftLanguageModes: [.v5]
)
