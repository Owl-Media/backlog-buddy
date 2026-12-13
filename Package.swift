// swift-tools-version: 6.2
import Foundation
import PackageDescription

// Release builds optimize for size; build.sh retries with -O if a compiler crashes on that.
let releaseOptimization = ProcessInfo.processInfo.environment["BACKLOGBUDDY_SWIFT_OPTIMIZE"] ?? "-Osize"
// Swift 6.2.4 emits incomplete DWARF 5 name indexes (including KeyPath entries),
// which fail dsymutil's input verification. DWARF 4 keeps full, valid debug info.
let debugInfoSettings: [SwiftSetting] = [
    .unsafeFlags(["-dwarf-version=4"], .when(platforms: [.macOS])),
]

let package = Package(
    name: "BacklogBuddy",
    platforms: [.macOS(.v15), .iOS(.v18)],
    targets: [
        .target(name: "BacklogBuddyCore", path: "Sources/backlog buddyCore"),
        .testTarget(name: "CoreTests", dependencies: ["BacklogBuddyCore"]),
        .executableTarget(
            name: "BacklogBuddy",
            dependencies: ["BacklogBuddyCore"],
            path: "Sources/backlog buddy",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                // Smaller code; SwiftUI does the heavy drawing, so the app's own code isn't hot.
                .unsafeFlags([releaseOptimization], .when(configuration: .release)),
            ]
        ),
        .testTarget(name: "BacklogBuddyTests", dependencies: ["BacklogBuddy"], path: "Tests/BacklogBuddyTests"),
        .testTarget(name: "DebugSymbolsTests", dependencies: ["BacklogBuddy"]),
    ]
)

// Apply after declaring targets so new test targets cannot silently retain DWARF 5.
for target in package.targets where [.regular, .executable, .test].contains(target.type) {
    target.swiftSettings = (target.swiftSettings ?? []) + debugInfoSettings
}
