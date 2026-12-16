import AccessTokensFeature
import AskAIClient
import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct SettingsView: View {
  @Bindable var store: StoreOf<SettingsFeature>
  @Environment(\.scenePhase) private var scenePhase

  public init(store: StoreOf<SettingsFeature>) {
    self.store = store
  }

  public var body: some View {
    NavigationStack {
      Form {
        account
        if store.showsConnect {
          connect
        }
        appearance
        reminder
        askAI
        privacyAndDeletion
      }
      .scrollContentBackground(.hidden)
      .background(Theme.background)
      .foregroundStyle(Theme.ink)
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .navigationDestination(item: $store.scope(\.tokens, action: \.tokens)) { tokensStore in
        AccessTokensView(store: tokensStore)
      }
      .navigationDestination(item: $store.scope(\.connect, action: \.connect)) { connectStore in
        ConnectAIView(store: connectStore)
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) {
            store.send(.closeButtonTapped)
          }
          .accessibilityIdentifier("settings.close")
        }
      }
    }
    .tint(Theme.ink)
    .onAppear { store.send(.onAppear) }
    .onChange(of: scenePhase) { _, phase in store.send(.scenePhaseChanged(phase)) }
    .alert("Delete your account?", isPresented: isAlertShown(.confirmDelete)) {
      Button("Cancel", role: .cancel) {}
      Button("Delete Account", role: .destructive) { store.send(.deleteConfirmed) }
        .accessibilityIdentifier("settings.deleteAccount.confirm")
    } message: {
      Text("Your deck, reviews, activity and feedback are deleted from the server. This can't be undone.")
    }
    .alert("Couldn't delete your account. Try again.", isPresented: isAlertShown(.deleteFailed)) {
      Button("OK", role: .cancel) {}
    }
  }

  private func isAlertShown(_ alert: SettingsFeature.State.Alert) -> Binding<Bool> {
    Binding(
      get: { store.alert == alert },
      set: { isShown in
        if !isShown { store.send(.alertDismissed) }
      }
    )
  }

  private var account: some View {
    Section("Account") {
      VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
        Text(store.accountTitle)
          .font(.body)
          .foregroundStyle(Theme.ink)
          .accessibilityIdentifier("settings.account.email")
        if let detail = store.accountDetail {
          Text(detail)
            .font(.meta)
            .foregroundStyle(Theme.secondaryInk)
        }
      }
      Button {
        store.send(.tokensTapped)
      } label: {
        HStack {
          Text("Access Tokens")
          Spacer()
          Image(systemName: "chevron.forward")
            .font(.meta.weight(.semibold))
            .foregroundStyle(Theme.secondaryInk)
        }
      }
      .accessibilityIdentifier("settings.tokens")
      Button("Sign Out") {
        store.send(.signOutButtonTapped)
      }
      .disabled(store.isSigningOut)
      .accessibilityIdentifier("settings.signOut")
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }

  private var connect: some View {
    Section {
      Button {
        store.send(.connectTapped)
      } label: {
        HStack {
          Text("Connect an AI App")
          Spacer()
          Image(systemName: "chevron.forward")
            .font(.meta.weight(.semibold))
            .foregroundStyle(Theme.secondaryInk)
        }
      }
      .accessibilityIdentifier("settings.connect")
    } footer: {
      Text("Let Claude, ChatGPT or Vibe read and add cards in your deck.")
        .foregroundStyle(Theme.secondaryInk)
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }

  /// Apart from Sign Out, so neither is tapped for the other; still one scroll from the top (5.1.1(v)).
  private var privacyAndDeletion: some View {
    Section {
      Button {
        store.send(.privacyTapped)
      } label: {
        HStack {
          Text("Privacy Policy")
          Spacer()
          Image(systemName: "arrow.up.right")
            .foregroundStyle(Theme.secondaryInk)
        }
      }
      .accessibilityAddTraits(.isLink)
      .accessibilityIdentifier("settings.privacy")
      Button(role: .destructive) {
        store.send(.deleteAccountButtonTapped)
      } label: {
        HStack {
          Text("Delete Account")
            .foregroundStyle(.red)
          Spacer()
          if store.isDeleting {
            ProgressView()
          }
        }
      }
      .disabled(store.isDeleting)
      .accessibilityIdentifier("settings.deleteAccount")
    } footer: {
      Text("Deletes your account and all its data from the server.")
        .foregroundStyle(Theme.secondaryInk)
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }

  private var appearance: some View {
    Section("Appearance") {
      Picker("Theme", selection: Binding(get: { store.theme }, set: { store.send(.themeTapped($0)) })) {
        ForEach(AppTheme.allCases, id: \.self) { theme in
          Text(theme.rawValue.capitalized).tag(theme)
        }
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier("settings.theme")
      Picker(
        "Card font",
        selection: Binding(get: { store.cardTypeface }, set: { store.send(.cardTypefacePicked($0)) })
      ) {
        ForEach(CardTypeface.allCases, id: \.self) { typeface in
          Text(typeface.title).tag(typeface)
        }
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier("settings.cardFont")
      Toggle(
        "Heavier first letter",
        isOn: Binding(get: { store.cardFirstLetter }, set: { store.send(.firstLetterToggled($0)) })
      )
      .tint(Theme.switchTrack)
      .accessibilityIdentifier("settings.firstLetter")
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }

  private var reminder: some View {
    Section {
      Toggle(
        "Streak reminder",
        isOn: Binding(get: { store.isReminderOn }, set: { store.send(.reminderToggled($0)) })
      )
      .tint(Theme.switchTrack)
      .disabled(store.reminderPermission == .denied)
      .accessibilityIdentifier("settings.reminder")
      if store.isReminderOn {
        DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
          .accessibilityIdentifier("settings.reminderTime")
      }
      if store.reminderPermission == .denied {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
          Text("Notifications are off for La Carte.")
            .font(.body)
            .foregroundStyle(Theme.secondaryInk)
            .accessibilityIdentifier("settings.reminderDenied")
          Button("Open Settings") {
            store.send(.reminderOpenSettingsTapped)
          }
          .buttonStyle(.borderless)
          .accessibilityIdentifier("settings.reminderOpenSettings")
        }
      }
    } header: {
      Text("Reminder")
    } footer: {
      Text(
        "A notification at this time when you have a streak and haven't reviewed today. You can miss one day a week "
          + "without losing your streak; two missed days in a row end it."
      )
      .foregroundStyle(Theme.secondaryInk)
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }

  /// The stored minutes after midnight as today's time, for the `DatePicker`, and back.
  private var reminderTime: Binding<Date> {
    Binding(
      get: {
        Calendar.current.date(
          bySettingHour: store.reminderMinute / 60, minute: store.reminderMinute % 60, second: 0, of: .now
        ) ?? .now
      },
      set: { time in
        let picked = Calendar.current.dateComponents([.hour, .minute], from: time)
        store.send(.reminderTimePicked(hour: picked.hour ?? 0, minute: picked.minute ?? 0))
      }
    )
  }

  private var askAI: some View {
    Section {
      Picker("App", selection: Binding(get: { store.aiApp }, set: { store.send(.aiAppPicked($0)) })) {
        ForEach(AIApp.allCases, id: \.self) { app in
          Text(app.title).tag(app)
        }
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier("settings.aiApp")
    } header: {
      Text("Ask AI")
    } footer: {
      Text("Ask about this card copies the card and opens this app.")
        .foregroundStyle(Theme.secondaryInk)
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }
}

#Preview("Settings") {
  SettingsView(store: Store(initialState: SettingsFeature.State()) { SettingsFeature() })
}

#Preview("Reminder denied") {
  var state = SettingsFeature.State()
  state.reminderPermission = .denied
  return SettingsView(store: Store(initialState: state) { SettingsFeature() })
}

#Preview("Delete confirmation") {
  var state = SettingsFeature.State()
  state.alert = .confirmDelete
  return SettingsView(store: Store(initialState: state) { SettingsFeature() })
}
