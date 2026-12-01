import ComposableArchitecture
import DesignSystem
import SwiftUI

struct ConnectAIView: View {
  @Bindable var store: StoreOf<ConnectAIFeature>

  var body: some View {
    Form {
      connectorURL
      ForEach(ConnectSection.allCases, id: \.self) { section in
        clients(section)
      }
      openOnMac
    }
    .scrollContentBackground(.hidden)
    .background(Theme.background)
    .foregroundStyle(Theme.ink)
    .navigationTitle("Connect an AI App")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: $store.scope(\.guide, action: \.guide)) { guideStore in
      ConnectGuideView(store: guideStore)
    }
    // Handoff (033d decision 6): a Mac on the same Apple Account offers to open the setup page.
    .userActivity(NSUserActivityTypeBrowsingWeb) { activity in
      activity.webpageURL = store.webURL
      activity.isEligibleForHandoff = true
    }
  }

  private var connectorURL: some View {
    Section {
      Text(store.mcpURL.absoluteString)
        .font(.body)
        .monospaced()
        .textSelection(.enabled)
        .accessibilityIdentifier("settings.connect.url")
      Button(store.urlCopied ? "Copied" : "Copy URL") {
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

  private func clients(_ section: ConnectSection) -> some View {
    Section {
      ForEach(section.apps) { app in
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
      Text(section.title)
    } footer: {
      Text(section.footer)
        .foregroundStyle(Theme.secondaryInk)
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }

  private var openOnMac: some View {
    Section {
      ShareLink(item: store.webURL) {
        Label("Open on Your Mac", systemImage: "laptopcomputer")
      }
      .accessibilityIdentifier("settings.connect.openOnMac")
    } footer: {
      Text("Sends this setup page to your computer with AirDrop, Messages or Notes. It has every command and no token.")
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
