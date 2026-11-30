import ComposableArchitecture
import DesignSystem
import SwiftUI

struct CreateTokenView: View {
  @Bindable var store: StoreOf<CreateTokenFeature>

  var body: some View {
    NavigationStack {
      Form {
        if let value = store.value {
          created(value)
        } else {
          form
        }
      }
      .scrollContentBackground(.hidden)
      .background(Theme.background)
      .foregroundStyle(Theme.ink)
      .navigationTitle(store.value == nil ? "New Token" : "Token Created")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if store.value == nil {
          ToolbarItem(placement: .cancellationAction) {
            Button(role: .cancel) {
              store.send(.cancelButtonTapped)
            }
            .accessibilityIdentifier("tokens.cancel")
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Create") {
              store.send(.createButtonTapped)
            }
            .disabled(!store.canCreate)
            .accessibilityIdentifier("tokens.create")
          }
        } else {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") {
              store.send(.doneButtonTapped)
            }
            .accessibilityIdentifier("tokens.done")
          }
        }
      }
    }
    .tint(Theme.ink)
    .interactiveDismissDisabled(store.isDismissDisabled)
  }

  private var form: some View {
    Section {
      TextField("Name", text: $store.name)
        .textInputAutocapitalization(.never)
        .tint(Theme.accent)
        .accessibilityIdentifier("tokens.name")
      Picker("Expires", selection: $store.expiry) {
        ForEach(CreateTokenFeature.Expiry.allCases, id: \.self) { expiry in
          Text(expiry.title).tag(expiry)
        }
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier("tokens.expiry")
    } footer: {
      if let message = store.errorMessage {
        Text(message)
          .foregroundStyle(Theme.ink)
      } else if store.isCreating {
        ProgressView()
      }
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }

  private func created(_ value: String) -> some View {
    Section {
      Text(value)
        .font(.body)
        .monospaced()
        .textSelection(.enabled)
        .accessibilityIdentifier("tokens.value")
      Button(store.isCopied ? "Copied" : "Copy") {
        store.send(.copyButtonTapped)
      }
      .accessibilityIdentifier("tokens.copy")
    } footer: {
      Text("You won't see this token again.")
        .foregroundStyle(Theme.secondaryInk)
    }
    .listRowBackground(Rectangle().fill(Theme.surface))
  }
}

#Preview("New token") {
  CreateTokenView(store: Store(initialState: CreateTokenFeature.State()) { CreateTokenFeature() })
}

#Preview("Token created") {
  var state = CreateTokenFeature.State()
  state.value = "lc_pat_mock3f2a1b0c9d8e4f7a8b6c5d4e3f2a1b0c"
  return CreateTokenView(store: Store(initialState: state) { CreateTokenFeature() })
}
