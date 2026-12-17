// swift-tools-version: 6.2
//
// Builds the app's domain layer on its own so it can be unit-tested with
// `swift test` on a Mac, without a simulator. The same source files are also
// compiled into the app target by Xcode.
//
// Because this target sees only Foundation and Combine, the build fails if the
// domain ever imports SwiftUI, UIKit or CoreLocation (NFR-15).
import PackageDescription

let package = Package(
    name: "CityExplorerDomain",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [
        .library(name: "Domain", targets: ["Domain"]),
    ],
    targets: [
        .target(
            name: "Domain",
            path: "CityExplorer/Model/Domain",
            swiftSettings: [
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .testTarget(
            name: "DomainTests",
            dependencies: ["Domain"],
            path: "Tests/DomainTests"
        ),
    ]
)
