import ComposableArchitecture
import DesignSystem
import SwiftUI

/// One app's guide sheet (spec 033 decision 4): numbered steps, the one button, a note. System glass at the medium
/// detent, so no background or row fills of its own.
struct ConnectGuideView: View {
  let store: StoreOf<ConnectAIFeature>
  let app: ConnectApp

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
          steps
          if let command = app.command(for: store.mcpURL) {
            Text(command)
              .font(.meta)
              .monospaced()
              .textSelection(.enabled)
              .accessibilityIdentifier("settings.connect.guide.command")
          }
          Button {
            store.send(.openButtonTapped)
          } label: {
            Text(store.copied == .command ? "Copied" : app.buttonTitle)
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
          .controlSize(.large)
          .accessibilityIdentifier("settings.connect.guide.open")
          Text(app.note)
            .font(.meta)
            .foregroundStyle(Theme.secondaryInk)
        }
        .padding(Theme.Spacing.m)
      }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("settings.connect.guide")
      .foregroundStyle(Theme.ink)
      .navigationTitle(app.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) {
            store.send(.guideDismissed)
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
      ForEach(Array(app.steps.enumerated()), id: \.offset) { index, step in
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
}

#Preview("Claude guide") {
  ConnectGuideView(
    store: Store(initialState: ConnectAIFeature.State(baseURL: URL(string: "https://la-carte.example")!)) {
      ConnectAIFeature()
    },
    app: .claude
  )
}

#Preview("Claude Code guide") {
  ConnectGuideView(
    store: Store(initialState: ConnectAIFeature.State(baseURL: URL(string: "https://la-carte.example")!)) {
      ConnectAIFeature()
    },
    app: .claudeCode
  )
}
