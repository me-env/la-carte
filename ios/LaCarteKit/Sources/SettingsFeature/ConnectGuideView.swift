import AccessTokensFeature
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// One client's guide sheet (specs 033, 033b, 033d): steps, the one prominent button, a note. Coding agents and
/// editors add their command, Share and "What it changes"; coding agents also the token fallback. System glass, so no
/// background or row fills of its own.
struct ConnectGuideView: View {
  @Bindable var store: StoreOf<ConnectGuideFeature>

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
          steps
          if let setup = store.setup {
            command(setup)
          } else {
            primaryButton
          }
          if let note = store.app.note {
            Text(note)
              .font(.meta)
              .foregroundStyle(Theme.secondaryInk)
          }
          if store.app.section == .codingAgents {
            tokenSection
          }
        }
        .padding(Theme.Spacing.m)
      }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("settings.connect.guide")
      .foregroundStyle(Theme.ink)
      .navigationTitle(store.app.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) {
            store.send(.closeButtonTapped)
          }
          .accessibilityIdentifier("settings.connect.guide.close")
        }
      }
    }
    .tint(Theme.ink)
    .presentationDetents([.medium, .large])
  }

  private var steps: some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
      ForEach(Array(store.steps.enumerated()), id: \.offset) { index, step in
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
          Text("\(index + 1).")
            .monospacedDigit()
          Text(step)
        }
        .font(.body)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("settings.connect.guide.steps")
  }

  private var primaryButton: some View {
    Button {
      store.send(.primaryButtonTapped)
    } label: {
      Text(store.copied == .command ? "Copied" : store.app.buttonTitle)
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.bordered)
    .controlSize(.large)
    .accessibilityIdentifier("settings.connect.guide.open")
  }

  private func command(_ setup: ConnectSetup) -> some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
      Text(setup.command)
        .font(.meta)
        .monospaced()
        .textSelection(.enabled)
        .accessibilityIdentifier("settings.connect.guide.command")
      primaryButton
      ShareLink(item: setup.command) {
        Label("Share", systemImage: "square.and.arrow.up")
      }
      .accessibilityIdentifier("settings.connect.guide.share")
      DisclosureGroup("What it changes") {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
          Text(setup.diff)
            .font(.meta)
            .monospaced()
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("settings.connect.guide.diff")
          Text(setup.diffNote)
            .font(.meta)
            .foregroundStyle(Theme.secondaryInk)
            .accessibilityIdentifier("settings.connect.guide.diffNote")
        }
        .padding(.top, Theme.Spacing.s)
      }
      .font(.meta)
      .foregroundStyle(Theme.secondaryInk)
      .accessibilityIdentifier("settings.connect.guide.changes")
    }
  }

  private var tokenSection: some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
      Text("No browser on that computer?")
        .font(.meta)
        .foregroundStyle(Theme.secondaryInk)
      if let token = store.token {
        Text(token)
          .font(.body)
          .monospaced()
          .textSelection(.enabled)
          .accessibilityIdentifier("settings.connect.guide.token")
        Button(store.copied == .token ? "Copied" : "Copy Token") {
          store.send(.copyTokenButtonTapped)
        }
        .accessibilityIdentifier("settings.connect.guide.copyToken")
        Text(store.tokenFootnote)
          .font(.meta)
          .foregroundStyle(Theme.secondaryInk)
      } else {
        LabeledContent("Expires") {
          Picker("Expires", selection: $store.tokenExpiry.sending(\.tokenExpiryChanged)) {
            ForEach(TokenExpiry.allCases, id: \.self) { expiry in
              Text(expiry.title).tag(expiry)
            }
          }
          .pickerStyle(.menu)
          .labelsHidden()
          .accessibilityIdentifier("settings.connect.guide.expiry")
        }
        .disabled(store.isCreatingToken)
        Button {
          store.send(.createTokenButtonTapped)
        } label: {
          if store.isCreatingToken {
            ProgressView()
          } else {
            Text("Create a Token for \(store.app.title)")
          }
        }
        .disabled(store.isCreatingToken)
        .accessibilityIdentifier("settings.connect.guide.createToken")
        if let error = store.tokenError {
          Text(error)
            .font(.meta)
            .accessibilityIdentifier("settings.connect.guide.error")
        }
      }
    }
    .padding(.top, Theme.Spacing.s)
  }
}

#Preview("Claude guide") {
  ConnectGuideView(
    store: Store(
      initialState: ConnectGuideFeature.State(app: .claude, mcpURL: URL(string: "https://la-carte.example/mcp")!)
    ) {
      ConnectGuideFeature()
    }
  )
}

#Preview("Codex guide") {
  ConnectGuideView(
    store: Store(
      initialState: ConnectGuideFeature.State(app: .codex, mcpURL: URL(string: "https://la-carte.example/mcp")!)
    ) {
      ConnectGuideFeature()
    }
  )
}

#Preview("Vibe CLI token") {
  var state = ConnectGuideFeature.State(app: .vibeCLI, mcpURL: URL(string: "https://la-carte.example/mcp")!)
  state.token = "lc_pat_mock3f2a1b0c9d8e4f7a8b6c5d4e3f2a1b0c"
  return ConnectGuideView(store: Store(initialState: state) { ConnectGuideFeature() })
}
