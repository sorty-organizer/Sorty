// swift-tools-version: 6.0
import Foundation
import PackageDescription

let isHotReloadBuild = ProcessInfo.processInfo.environment["SORTY_HOT_RELOAD"] == "true"

var sortyLibDependencies: [Target.Dependency] = [
    .product(name: "Permiso", package: "Permiso"),
    .product(name: "Beam", package: "beam"),
    .product(name: "PostHog", package: "posthog-ios"),
    .product(name: "Sentry", package: "sentry-cocoa"),
    .product(name: "Sparkle", package: "Sparkle")
]

// Keep InjectionLite out of every normal Sorty app build. `make hot` opts into
// the runtime when SwiftPM evaluates this manifest.
if isHotReloadBuild {
    sortyLibDependencies.append(
        .product(name: "InjectionLite", package: "InjectionLite")
    )
}

var sortyAppSwiftSettings: [SwiftSetting] = [
    .define("DEBUG", .when(configuration: .debug)),
    .unsafeFlags(["-enable-batch-mode"], .when(configuration: .debug)),
    .unsafeFlags(["-no-whole-module-optimization", "-enable-batch-mode", "-Osize", "-gline-tables-only"], .when(configuration: .release))
]
var sortyLibSwiftSettings = sortyAppSwiftSettings + [
    .unsafeFlags(["-strict-concurrency=minimal"])
]
var sortyLinkerSettings: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "-no_deduplicate"], .when(configuration: .debug))
]

// Opt in while investigating compile hotspots without changing normal builds.
if ProcessInfo.processInfo.environment["SORTY_TYPECHECK_DIAGNOSTICS"] == "true" {
    let diagnostics = SwiftSetting.unsafeFlags([
        "-Xfrontend", "-warn-long-expression-type-checking=100",
        "-Xfrontend", "-warn-long-function-bodies=100"
    ], .when(configuration: .debug))
    sortyLibSwiftSettings.append(diagnostics)
    sortyAppSwiftSettings.append(diagnostics)
} else {
    // Batched builds otherwise repeat diagnostics for many primary files.
    sortyLibSwiftSettings.append(.unsafeFlags(["-suppress-warnings"]))
}

if isHotReloadBuild {
    let opaqueTypeErasure = SwiftSetting.unsafeFlags(
        ["-Xfrontend", "-enable-experimental-opaque-type-erasure"],
        .when(configuration: .debug)
    )
    let interposable = LinkerSetting.unsafeFlags(
        ["-Xlinker", "-interposable"],
        .when(configuration: .debug)
    )
    sortyLibSwiftSettings.append(opaqueTypeErasure)
    sortyLinkerSettings.append(interposable)
    sortyAppSwiftSettings.append(opaqueTypeErasure)
}

var packageProducts: [Product] = [
    .library(name: "SortyQualitySupport", targets: ["SortyQualitySupport"]),
    .library(name: "SortyFileSystem", targets: ["SortyFileSystem"]),
    .library(name: "SortyModels", targets: ["SortyModels"]),
    .library(name: "SortyAI", targets: ["SortyAI"]),
    .library(name: "SortyLearnings", targets: ["SortyLearnings"]),
    .library(name: "SortyFS", targets: ["SortyFS"]),
    .library(name: "SortyOrganizer", targets: ["SortyOrganizer"]),
    .library(name: "SortyCore", targets: ["SortyCore"]),
    .library(name: "SortyUI", targets: ["SortyUI"]),
    .library(name: "SortyOnboardingUI", targets: ["SortyOnboardingUI"]),
    .library(name: "SortySettingsUI", targets: ["SortySettingsUI"]),
    .library(name: "SortyWatchedFoldersUI", targets: ["SortyWatchedFoldersUI"]),
    .library(name: "SortyDuplicatesUI", targets: ["SortyDuplicatesUI"]),
    .library(name: "SortyRulesUI", targets: ["SortyRulesUI"]),
    .library(name: "SortyHistoryUI", targets: ["SortyHistoryUI"]),
    .library(name: "SortyPreviewUI", targets: ["SortyPreviewUI"]),
    .library(
        name: "SortyLib",
        targets: ["SortyLib"]),
    .executable(
        name: "SortyApp",
        targets: ["SortyApp"]),
    .executable(
        name: "SortyQuality",
        targets: ["SortyQuality"])
]
var packageTargets: [Target] = [
    .target(name: "SortyQualitySupport", path: "Sources/SortyQualitySupport"),
    .target(
        name: "SortyFileSystem",
        path: "Sources/SortyFileSystem",
        swiftSettings: sortyLibSwiftSettings
    ),
    .target(
        name: "SortyModels",
        dependencies: ["SortyFileSystem"],
        path: "Sources/SortyModels",
        swiftSettings: sortyLibSwiftSettings
    ),
    .target(
        name: "SortyAI",
        dependencies: ["SortyFileSystem", "SortyModels"],
        path: "Sources/SortyAI",
        swiftSettings: sortyLibSwiftSettings
    ),
    .target(
        name: "SortyLearnings",
        dependencies: ["SortyFileSystem", "SortyModels", "SortyAI"],
        path: "Sources/SortyLearnings",
        swiftSettings: sortyLibSwiftSettings
    ),
    .target(
        name: "SortyFS",
        dependencies: ["SortyFileSystem", "SortyModels"],
        path: "Sources/SortyFS",
        swiftSettings: sortyLibSwiftSettings
    ),
    .target(
        name: "SortyOrganizer",
        dependencies: ["SortyFileSystem", "SortyModels", "SortyAI", "SortyLearnings", "SortyFS"],
        path: "Sources/SortyOrganizer",
        swiftSettings: sortyLibSwiftSettings
    ),
    .target(
        name: "SortyCore",
        dependencies: ["SortyFileSystem", "SortyModels", "SortyAI", "SortyLearnings", "SortyFS", "SortyOrganizer"] + sortyLibDependencies,
        path: "Sources/SortyCore",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    // SortyLib is split into several UI modules so editing one view only
    // re-emits that module's interface instead of all 69k lines of SwiftUI.
    // SortyUI holds shared components and AppState; SortyLib is the app shell.
    .target(
        name: "SortyUI",
        dependencies: ["SortyCore"] + sortyLibDependencies,
        path: "Sources/SortyUI",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .target(
        name: "SortyPreviewUI",
        dependencies: ["SortyUI"] + sortyLibDependencies,
        path: "Sources/SortyPreviewUI",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .target(
        name: "SortyHistoryUI",
        dependencies: ["SortyUI", "SortyPreviewUI"] + sortyLibDependencies,
        path: "Sources/SortyHistoryUI",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .target(
        name: "SortyRulesUI",
        dependencies: ["SortyUI"] + sortyLibDependencies,
        path: "Sources/SortyRulesUI",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .target(
        name: "SortyDuplicatesUI",
        dependencies: ["SortyUI"] + sortyLibDependencies,
        path: "Sources/SortyDuplicatesUI",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .target(
        name: "SortyWatchedFoldersUI",
        dependencies: ["SortyUI", "SortyHistoryUI"] + sortyLibDependencies,
        path: "Sources/SortyWatchedFoldersUI",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .target(
        name: "SortySettingsUI",
        dependencies: ["SortyUI"] + sortyLibDependencies,
        path: "Sources/SortySettingsUI",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .target(
        name: "SortyOnboardingUI",
        dependencies: ["SortyUI"] + sortyLibDependencies,
        path: "Sources/SortyOnboardingUI",
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .target(
        name: "SortyLib",
        dependencies: ["SortyCore", "SortyUI", "SortyPreviewUI", "SortyHistoryUI", "SortyRulesUI", "SortyDuplicatesUI", "SortyWatchedFoldersUI", "SortySettingsUI", "SortyOnboardingUI"] + sortyLibDependencies,
        path: "Sources/SortyLib",
        resources: [
            // NOTE: Assets.xcassets is managed by Xcode project for proper .car compilation
            // SPM only handles the Images directory as PNG fallbacks
            .copy("Resources/Images"),
            .copy("Resources/AppIcons"),
            .copy("Resources/Shaders"),
            .copy("Resources/SortyAppRepair.entitlements"),
            .process("Resources/Localizable.xcstrings"),
            .process("Resources/SortyMascotTemplate.svg")
            // NOTE: Demo videos (*.mp4) and onboarding audio (*.m4a) stay out
            // of SPM on purpose: scripts/build.sh stages them from
            // Sources/SortyLib/Resources via copy_resources_safely, so
            // SwiftPM does not restage/re-hash them after source rebuilds.
        ],
        swiftSettings: sortyLibSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .executableTarget(
        name: "SortyApp",
        dependencies: ["SortyLib"],
        path: "Sources/SortyApp",
        swiftSettings: sortyAppSwiftSettings,
        linkerSettings: sortyLinkerSettings
    ),
    .executableTarget(
        name: "SortyQuality",
        dependencies: ["SortyQualitySupport", "SortyOrganizer", "SortyModels"],
        path: "Sources/SortyQuality"
    ),
    .testTarget(
        name: "SortyTests",
        dependencies: ["SortyLib", "SortyCore", "SortyOrganizer", "SortyFS", "SortyLearnings", "SortyAI", "SortyModels", "SortyFileSystem", "SortyQualitySupport"],
        path: "Tests/SortyTests",
        // Same flags as the lib targets so tests share one incremental
        // compilation signature instead of invalidating it (see Makefile).
        swiftSettings: sortyLibSwiftSettings
    )
]
var packageDependencies: [Package.Dependency] = [
    // Upstream Permiso currently targets macOS 26, so Sorty vendors a local
    // package variant that preserves the same overlay UI on macOS 15.
    .package(path: "Packages/Permiso"),
    // Beam 0.1.0 is vendored so its shader loader can resolve SwiftPM
    // resources from a signed macOS app's Contents/Resources directory.
    .package(path: "Packages/Beam"),
    .package(
        url: "https://github.com/PostHog/posthog-ios.git",
        exact: "3.93.6"
    ),
    // Expose only the pinned Sentry binary we link, avoiding downloads of
    // six unused variants from the upstream package manifest.
    .package(path: "Packages/sentry-cocoa"),
    // Exact on purpose: Release resolves through xcodebuild, whose lockfile is
    // gitignored, so a range would ship whatever Sparkle is newest that day.
    // Upgrade deliberately and test an installed update.
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0")
]

if isHotReloadBuild {
    // Pinned InjectionLite sources with Sorty's reentrant-save protection.
    packageDependencies.append(.package(path: "Packages/InjectionLite"))
    packageProducts.append(
        .executable(
            name: "SortyHotReloadPreparer",
            targets: ["SortyHotReloadPreparer"])
    )
    packageTargets.append(
        .executableTarget(
            name: "SortyHotReloadPreparer",
            dependencies: [
                .product(name: "InjectionImpl", package: "InjectionLite")
            ],
            path: "Sources/SortyHotReloadPreparer"
        )
    )
}

let package = Package(
    name: "Sorty",
    platforms: [
        .macOS(.v15)
    ],
    products: packageProducts,
    dependencies: packageDependencies,
    targets: packageTargets
)
