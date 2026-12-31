// swift-tools-version: 5.10
import PackageDescription

/// Updates the app when it was downloaded rather than built here: see `Updater`.
let sparkle = Target.binaryTarget(
    name: "Sparkle",
    url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
    checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15")

let package = Package(
    name: "Flatroom",
    platforms: [.macOS("14.2")],
    products: [
        .library(name: "AudioEngine", targets: ["AudioEngine"]),
        .executable(name: "TapTest", targets: ["TapTest"]),
        .executable(name: "Flatroom", targets: ["Flatroom"]),
    ],
    targets: [
        sparkle,
        .target(name: "AudioEngine"),
        .executableTarget(name: "TapTest", dependencies: ["AudioEngine"]),
        .executableTarget(name: "ConvolverCheck", dependencies: ["AudioEngine"]),
        .executableTarget(name: "Flatroom", dependencies: ["AudioEngine", "Sparkle"],
                          // Where scripts/build-app.sh puts Sparkle. SwiftPM itself adds the build folder.
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
    ]
)
