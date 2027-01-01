// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "LaCarteKit",
  platforms: [.iOS(.v26)],
  products: [
    .library(name: "AppFeature", targets: ["AppFeature"]),
    .library(name: "DeckWidget", targets: ["DeckWidget"]),
  ],
  dependencies: [
    .package(
      url: "https://github.com/pointfreeco/swift-composable-architecture",
      from: "1.26.2",
      traits: ["ComposableArchitecture2Deprecations"]
    ),
    .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.17.2"),
  ],
  targets: [
    // MARK: Features (one module per feature, all built with TCA)
    .target(
      name: "AppFeature",
      dependencies: [
        "ActivityClient",
        "DeckFeature",
        "DeckWidget",
        "DesignSystem",
        "NoteEditorFeature",
        "ReminderClient",
        "SettingsFeature",
        "SignInFeature",
        "StudyFeature",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),
    .testTarget(
      name: "AppFeatureTests",
      dependencies: [
        "AppFeature", "APIClient", "DeckFeature", "DesignSystem", "NoteEditorFeature", "ReminderClient", "SettingsFeature",
        "SignInFeature", "StudyFeature",
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
      ]
    ),
    // Own bundle: its window renders hold the main actor for seconds, which starved the TestStore tests beside it.
    .testTarget(
      name: "ScreenColorTests",
      dependencies: [
        "APIClient", "CurvesFeature", "DeckFeature", "DeckWidget", "DesignSystem", "NoteEditorFeature", "SettingsFeature",
        "SignInFeature", "StudyFeature",
      ]
    ),
    .target(
      name: "NoteEditorFeature",
      dependencies: [
        "APIClient",
        "ActivityClient",
        "DesignSystem",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),
    .testTarget(name: "NoteEditorFeatureTests", dependencies: ["NoteEditorFeature", "ActivityClient", "APIClient"]),
    .target(
      name: "DeckFeature",
      dependencies: [
        "APIClient",
        "ActivityClient",
        "DesignSystem",
        "NoteEditorFeature",
        "SettingsFeature",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),
    .testTarget(
      name: "DeckFeatureTests",
      dependencies: [
        "DeckFeature", "ActivityClient", "APIClient", "NoteEditorFeature", "SettingsFeature",
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
      ]
    ),
    .target(
      name: "AccessTokensFeature",
      dependencies: [
        "APIClient",
        "AskAIClient",
        "DesignSystem",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),
    .testTarget(name: "AccessTokensFeatureTests", dependencies: ["AccessTokensFeature", "APIClient", "AskAIClient"]),
    .target(
      name: "SettingsFeature",
      dependencies: [
        "AccessTokensFeature",
        "APIClient",
        "ActivityClient",
        "AskAIClient",
        "DesignSystem",
        "ReminderClient",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),
    .testTarget(
      name: "SettingsFeatureTests",
      dependencies: [
        "SettingsFeature", "AccessTokensFeature", "ActivityClient", "APIClient", "AskAIClient", "DesignSystem", "ReminderClient",
      ]
    ),
    .target(
      name: "SignInFeature",
      dependencies: [
        "APIClient",
        "DesignSystem",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),
    .testTarget(name: "SignInFeatureTests", dependencies: ["SignInFeature", "APIClient"]),
    .target(
      name: "CurvesFeature",
      dependencies: [
        "APIClient",
        "DesignSystem",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),
    .testTarget(name: "CurvesFeatureTests", dependencies: ["CurvesFeature", "APIClient", "DesignSystem"]),
    .target(
      name: "StudyFeature",
      dependencies: [
        "APIClient",
        "ActivityClient",
        "AskAIClient",
        "CurvesFeature",
        "DesignSystem",
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
      ]
    ),
    .testTarget(
      name: "StudyFeatureTests",
      dependencies: [
        "StudyFeature", "ActivityClient", "APIClient", "AskAIClient", "CurvesFeature", "DesignSystem",
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
      ]
    ),

    // MARK: Clients (dependencies, no UI, no TCA)
    .target(
      name: "ActivityClient",
      dependencies: [
        "APIClient",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ]
    ),
    .testTarget(name: "ActivityClientTests", dependencies: ["ActivityClient", "APIClient"]),
    .target(
      name: "APIClient",
      dependencies: [
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ]
    ),
    .testTarget(name: "APIClientTests", dependencies: ["APIClient"]),
    .target(
      name: "AskAIClient",
      dependencies: [
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ]
    ),
    .testTarget(name: "AskAIClientTests", dependencies: ["AskAIClient"]),
    // Never linked by the widget: notifications and the background refresh are the app's (spec 055).
    .target(
      name: "ReminderClient",
      dependencies: [
        "APIClient",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ]
    ),
    .testTarget(name: "ReminderClientTests", dependencies: ["ReminderClient", "APIClient"]),

    // MARK: Widget (plain SwiftUI + WidgetKit, no TCA; spec 007)
    .target(name: "DeckWidget", dependencies: ["APIClient", "DesignSystem"]),
    .testTarget(name: "DeckWidgetTests", dependencies: ["DeckWidget", "APIClient"]),

    // MARK: UI foundation (no TCA)
    // Resources: Google's "G" and a Google Sans subset for `ContinueWithGoogleButton` (spec 030c).
    .target(name: "DesignSystem", dependencies: ["APIClient"], resources: [.process("Resources")]),
    .testTarget(
      name: "DesignSystemTests", dependencies: ["DesignSystem", "APIClient"],
      exclude: ["Fixtures/make-geoShape-web.ts"], resources: [.copy("Fixtures/geoShape-web.json"), .copy("Fixtures/anvers-map.json")]
    ),
  ],
  swiftLanguageModes: [.v6]
)
