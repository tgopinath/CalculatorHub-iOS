// swift-tools-version:5.9
// Calculator Hub's maths, kept free of UI so it can be tested on a Mac with `swift test`.
import PackageDescription

let package = Package(
    name: "CalculatorHubCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "CalculatorHubCore", targets: ["CalculatorHubCore"])],
    targets: [
        .target(name: "CalculatorHubCore"),
        .testTarget(name: "CalculatorHubCoreTests", dependencies: ["CalculatorHubCore"]),
    ]
)
