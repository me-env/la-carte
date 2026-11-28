import AuthenticationServices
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
  /// While one signs in, the other is disabled; the tapped one keeps its look and ignores taps (the reducer).
  private var providerButtons: some View {
    VStack(spacing: 12) {
      ContinueWithAppleButton(isLoading: store.signingInWith == .apple) {
        store.send(.appleButtonTapped)
      }
      .disabled(!store.hasServer || store.signingInWith == .google)
      .accessibilityIdentifier("signIn.apple")
      ContinueWithGoogleButton(isLoading: store.signingInWith == .google) {
        store.send(.googleButtonTapped)
      }
      .disabled(!store.hasServer || store.signingInWith == .apple)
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

/// Apple's own "Continue with Apple" button (spec 030f decision 4), drawn inside a plain `Button` so the tap goes to
/// the reducer, which runs the sign-in itself. Black in light, white in dark and forest.
private struct ContinueWithAppleButton: View {
  let isLoading: Bool
  let action: () -> Void
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    Button(action: action) {
      AppleIDButtonArtwork(style: colorScheme == .dark ? .white : .black)
        .id(colorScheme)
        .frame(height: 50)
        .clipShape(.capsule)
        .overlay(alignment: .trailing) {
          if isLoading {
            // The button's label colour: Apple's brand colours, like Google's in `ContinueWithGoogleButton`.
            ProgressView()
              .tint(colorScheme == .dark ? Color.black : Color.white)
              .padding(.trailing, 20)
          }
        }
    }
    .buttonStyle(AppleButtonStyle())
    .accessibilityLabel("Continue with Apple")
    .accessibilityValue(isLoading ? "Signing in" : "")
  }
}

/// Apple's `ASAuthorizationAppleIDButton` as artwork only: SwiftUI's `SignInWithAppleButton` keeps taking touches
/// and adds its own accessibility element even under `allowsHitTesting(false)`, so the wrapping `Button` never fired.
private struct AppleIDButtonArtwork: UIViewRepresentable {
  let style: ASAuthorizationAppleIDButton.Style

  func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
    let button = ASAuthorizationAppleIDButton(authorizationButtonType: .continue, authorizationButtonStyle: style)
    button.isUserInteractionEnabled = false
    button.isAccessibilityElement = false
    button.accessibilityElementsHidden = true
    return button
  }

  func updateUIView(_ uiView: ASAuthorizationAppleIDButton, context: Context) {}
}

/// The same pressed and disabled feedback as Google's pill: the Apple view itself takes no touches.
private struct AppleButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.38)
      .animation(Theme.Motion.standard, value: configuration.isPressed)
  }
}

#Preview("Idle") {
  SignInView(store: Store(initialState: SignInFeature.State()) { SignInFeature() })
}

#Preview("Signing in with Apple") {
  var state = SignInFeature.State()
  state.status = .signingIn(.apple)
  return SignInView(store: Store(initialState: state) { SignInFeature() })
}

#Preview("Session expired") {
  SignInView(store: Store(initialState: SignInFeature.State(message: .sessionExpired)) { SignInFeature() })
}

#Preview("No server") {
  SignInView(store: Store(initialState: SignInFeature.State(message: .noServer)) { SignInFeature() })
}
