import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct SignInView: View {
  let store: StoreOf<SignInFeature>

  public init(store: StoreOf<SignInFeature>) {
    self.store = store
  }

  public var body: some View {
    ZStack {
      // Pinned 30 pt above the middle, so no state below moves it.
      header
        .offset(y: -30)
      VStack(spacing: Theme.Spacing.m) {
        Spacer()
        providerButtons
        footer
      }
    }
    .padding(.horizontal, Theme.Spacing.l)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Theme.background)
    .sensoryFeedback(trigger: store.status) { _, status in
      switch status {
      case .failed: .error
      case .signedIn: .success
      case .idle, .signingIn: nil
      }
    }
  }

  private var header: some View {
    VStack(spacing: 0) {
      LaCarteLaunchMark()
        .frame(width: 80, height: 80)
        .accessibilityHidden(true)
      Text("la-carte")
        .font(.screenTitle)
        .foregroundStyle(Theme.ink)
        .padding(.top, Theme.Spacing.m)
      Text("Sign in to get your deck.")
        .font(.body)
        .foregroundStyle(Theme.secondaryInk)
        .padding(.top, Theme.Spacing.s)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("la-carte. Sign in to get your deck.")
    .accessibilityAddTraits(.isHeader)
  }

  /// One full-width button per identity provider, all the same size; Sign in with Apple goes above Google (030f).
  private var providerButtons: some View {
    VStack(spacing: Theme.Spacing.m) {
      ContinueWithGoogleButton(isLoading: store.isSigningIn) {
        store.send(.googleButtonTapped)
      }
      .disabled(!store.hasServer)
      .accessibilityIdentifier("signIn.google")
    }
  }

  private var footer: some View {
    VStack(spacing: 0) {
      // Always laid out (one line when empty), so a message never moves the buttons.
      Text(store.message?.text ?? " ")
        .font(.meta)
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .accessibilityHidden(store.message == nil)
        .accessibilityIdentifier("signIn.error")
      if store.hasServer {
        Button("Privacy") {
          store.send(.privacyTapped)
        }
        .font(.meta)
        .foregroundStyle(Theme.ink)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("signIn.privacy")
      } else {
        Color.clear.frame(height: 44)
      }
    }
  }
}

#Preview("Idle") {
  SignInView(store: Store(initialState: SignInFeature.State()) { SignInFeature() })
}

#Preview("Session expired") {
  SignInView(store: Store(initialState: SignInFeature.State(message: .sessionExpired)) { SignInFeature() })
}

#Preview("No server") {
  SignInView(store: Store(initialState: SignInFeature.State(message: .noServer)) { SignInFeature() })
}
