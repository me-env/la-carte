import ComposableArchitecture
import DesignSystem
import SwiftUI

struct ConnectAIView: View {
  let store: StoreOf<ConnectAIFeature>

  var body: some View {
    Form {
      connectorURL
      apps
    }
    .scrollContentBackground(.hidden)
    .background(Theme.background)
    .foregroundStyle(Theme.ink)
    .navigationTitle("Connect an AI App")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: guide) { app in
      ConnectGuideView(store: store, app: app)
    }
  }

  /// The swipe-down dismissal; opening and the close button go through their own actions.
  private var guide: Binding<ConnectApp?> {
    Binding(
      get: { store.guide },
      set: { app in
        if app == nil { store.send(.guideDismissed) }
      }
    )
  }

  private var connectorURL: some View {
    Section {
      Text(store.mcpURL.absoluteString)
        .font(.body)
        .monospaced()
        .textSelection(.enabled)
        .accessibilityIdentifier("settings.connect.url")
      Button(store.copied == .url ? "Copied" : "Copy URL") {
        store.send(.copyURLButtonTapped)
      }
      .accessibilityIdentifier("settings.connect.copyURL")
    } header: {
      Text("Connector URL")
    } footer: {
      Text("Paste it into any app that supports MCP connectors.")
        .foregroundStyle(Theme.secondaryInk)
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }

  private var apps: some View {
    Section {
      ForEach(ConnectApp.allCases) { app in
        Button {
          store.send(.appTapped(app))
        } label: {
          VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(app.title)
              .font(.body)
              .foregroundStyle(Theme.ink)
            Text(app.detail)
              .font(.meta)
              .foregroundStyle(Theme.secondaryInk)
          }
        }
        .accessibilityIdentifier("settings.connect.app.\(app.rawValue)")
      }
    } header: {
      Text("Apps")
    } footer: {
      Text("Each app asks you to sign in to La Carte. If an app asks for a token instead, create one in Access Tokens.")
        .foregroundStyle(Theme.secondaryInk)
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }
}

#Preview("Connect an AI App") {
  NavigationStack {
    ConnectAIView(
      store: Store(initialState: ConnectAIFeature.State(baseURL: URL(string: "https://la-carte.example")!)) {
        ConnectAIFeature()
      }
    )
  }
}
