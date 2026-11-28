// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Banished",
    platforms: [.iOS(.v16), .tvOS(.v16), .macOS(.v13)],
    products: [.library(name: "BanishedRules", targets: ["BanishedRules"])],
    targets: [.target(name: "BanishedRules"), .testTarget(name: "BanishedRulesTests", dependencies: ["BanishedRules"])]
)
