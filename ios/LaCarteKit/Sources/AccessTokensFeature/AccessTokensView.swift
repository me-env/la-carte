import APIClient
import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct AccessTokensView: View {
  @Bindable var store: StoreOf<AccessTokensFeature>

  public init(store: StoreOf<AccessTokensFeature>) {
    self.store = store
  }

  public var body: some View {
    Form {
      Section {
        if store.tokens.isEmpty {
          placeholder
        }
        ForEach(store.tokens) { token in
          row(token)
        }
      } footer: {
        Text("A token lets a script or an MCP client use your deck. Keep it secret, like a password.")
          .foregroundStyle(Theme.secondaryInk)
      }
      .listRowBackground(Rectangle().fill(Theme.surface))
    }
    .scrollContentBackground(.hidden)
    .background(Theme.background)
    .foregroundStyle(Theme.ink)
    .navigationTitle("Access Tokens")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("New Token", systemImage: "plus") {
          store.send(.addButtonTapped)
        }
        .accessibilityIdentifier("tokens.add")
      }
    }
    .onAppear { store.send(.onAppear) }
    .sheet(item: $store.scope(\.destination?.create, action: \.destination.create)) { createStore in
      CreateTokenView(store: createStore)
    }
    .alert($store.scope(\.destination?.alert, action: \.destination.alert))
  }

  @ViewBuilder
  private var placeholder: some View {
    if store.isLoading {
      ProgressView()
        .frame(maxWidth: .infinity)
    } else {
      Text(store.loadFailed ? "Couldn't load your tokens." : "No access tokens.")
        .font(.body)
        .foregroundStyle(Theme.secondaryInk)
    }
  }

  private func row(_ token: PersonalToken) -> some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
      Text(token.name ?? "Unnamed")
        .font(.body)
        .foregroundStyle(Theme.ink)
      Group {
        Text("Created \(token.createdAt, format: .dateTime.day().month().year())")
        if let lastUsed = token.lastUsedAt {
          Text("Last used \(lastUsed, format: .relative(presentation: .named))")
        } else {
          Text("Never used")
        }
        if let expiry = token.expiresAt {
          Text("Expires \(expiry, format: .dateTime.day().month().year())")
        }
      }
      .font(.meta)
      .foregroundStyle(Theme.secondaryInk)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("tokens.row.\(token.id.uuidString.lowercased())")
    .swipeActions {
      revokeButton(token)
    }
    .contextMenu {
      revokeButton(token)
    }
  }

  private func revokeButton(_ token: PersonalToken) -> some View {
    Button("Revoke", systemImage: "trash", role: .destructive) {
      store.send(.revokeSwiped(token.id))
    }
    .accessibilityIdentifier("tokens.revoke")
  }
}

#Preview("Access tokens") {
  NavigationStack {
    AccessTokensView(store: Store(initialState: AccessTokensFeature.State()) { AccessTokensFeature() })
  }
  .tint(Theme.ink)
}
