// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NetPref",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
    targets: [
        .target(name: "BoundProbe", linkerSettings: [.linkedLibrary("curl")]),
        .target(name: "NetPrefCore", dependencies: ["BoundProbe"]),
        .executableTarget(name: "NetPref", dependencies: [
            "NetPrefCore", .product(name: "Sparkle", package: "Sparkle")
        ], linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .executableTarget(name: "NetPrefSwitchHelper", dependencies: ["NetPrefCore"]),
        .testTarget(name: "NetPrefCoreTests", dependencies: ["NetPrefCore"]),
    ]
)
