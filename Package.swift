// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "okiTerm",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.2.0"),
    ],
    targets: [
        // greg's eye renderer (Swift port of github.com/zak799/greg).
        .target(name: "GregKit"),
        .executableTarget(name: "okiTerm", dependencies: ["SwiftTerm", "GregKit"]),
    ]
)
