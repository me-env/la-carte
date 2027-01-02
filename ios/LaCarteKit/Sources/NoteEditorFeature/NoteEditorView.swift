import APIClient
import ComposableArchitecture
import DesignSystem
import SwiftUI
import UIKit

public struct NoteEditorView: View {
  @Bindable var store: StoreOf<NoteEditorFeature>
  @FocusState private var focusedField: String?
  /// Set once UIKit really starts editing a field: `focusedField` can read "front" while nothing is first responder.
  @State private var didBeginEditing = false
  /// The preview URL that failed to load, if any; a new URL clears the footer until it fails too.
  @State private var failedPhotoURL: URL?

  public init(store: StoreOf<NoteEditorFeature>) {
    self.store = store
  }

  /// A focus request made while the sheet is still presenting can be dropped by UIKit while `focusedField` already
  /// reads "front" (spec 002 #6, CI flake), so re-request it (nil, then "front") until a field really begins editing,
  /// for at most 10 s. Never overrides a field the user picked.
  private func focusFrontUntilEditing() async {
    guard store.note == nil else { return }
    for attempt in 0..<40 {
      do {
        if attempt > 0 {
          focusedField = nil
          try await Task.sleep(for: .milliseconds(50))
        }
        guard !didBeginEditing, focusedField == nil else { return }
        focusedField = "front"
        try await Task.sleep(for: .milliseconds(200))
      } catch {
        return
      }
      guard !didBeginEditing, focusedField == nil || focusedField == "front" else { return }
    }
  }

  public var body: some View {
    NavigationStack {
      Form {
        if store.note == nil {
          Section {
            Picker("Type", selection: $store.type.sending(\.typeChanged)) {
              Text("Basic").tag(NoteType.basic)
              Text("Person").tag(NoteType.person)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("editor.type")
          }
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets())
        }
        switch store.type {
        case .basic:
          Section {
            field("front", prompt: "Word or question")
              .task { await focusFrontUntilEditing() }
            field("back", prompt: "Answer")
          }
        case .person:
          photoSection
          Section {
            field("name", prompt: "Name")
            field("description", prompt: "Role, or how you know them")
              .lineLimit(1...3)
          }
        case .station:
          stationSections
        case .location:
          locationSections
        }
        if !store.isReadOnly {
          directionsSection
        }
      }
      .scrollContentBackground(.hidden)
      .background(Theme.background)
      .foregroundStyle(Theme.ink)
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) {
            store.send(.closeButtonTapped)
          }
          .accessibilityIdentifier("editor.close")
        }
        if !store.isReadOnly {
          ToolbarItem(placement: .confirmationAction) {
            Button(role: .confirm) {
              store.send(.saveButtonTapped)
            }
            .disabled(!store.canSave)
            .accessibilityLabel("Save")
            .accessibilityIdentifier("editor.save")
          }
        }
      }
      .confirmationDialog(
        "Discard changes?", isPresented: $store.isDiscardDialogPresented, titleVisibility: .visible
      ) {
        Button("Discard", role: .destructive) {
          store.send(.discardTapped)
        }
        .accessibilityIdentifier("editor.discard")
        Button("Keep editing", role: .cancel) {}
          .accessibilityIdentifier("editor.keepEditing")
      }
    }
    .tint(Theme.ink)
    .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { _ in
      didBeginEditing = true
    }
    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in
      didBeginEditing = true
    }
    .interactiveDismissDisabled(store.hasChanges)
    .sensoryFeedback(.error, trigger: store.saveFailed) { _, new in new }
  }

  private var title: String {
    switch (store.type, store.note == nil) {
    case (.basic, true): "New card"
    case (.basic, false): "Edit card"
    case (.person, true): "New person"
    case (.person, false): "Edit person"
    case (.station, _): "Station"
    case (.location, _): "Place"
    }
  }

  /// A station, read-only (spec 039 AC 25): name, network and lines, its cards, then the data's credit.
  @ViewBuilder private var stationSections: some View {
    Section {
      VStack(alignment: .leading, spacing: Theme.Spacing.s) {
        Text(store.fields["name"] ?? "")
          .foregroundStyle(Theme.ink)
        Text(store.fields["network"] ?? "")
          .foregroundStyle(Theme.secondaryInk)
        if let lines = store.note?.station?.lines, !lines.isEmpty {
          TransitLinesRow(
            lines: lines, revealed: true, size: Theme.Station.roundelSmall, font: Theme.Station.roundelSmallFont,
            roundelIdentifier: "editor.station.line"
          )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("editor.station.lines")
            .padding(.top, Theme.Spacing.xs)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("editor.station")
      .listRowBackground(Rectangle().fill(Theme.surface))
    }
    Section {
      // One plain row per card, each `editor.station.cards` (the list's rows, in order).
      ForEach(store.note?.cards ?? []) { card in
        Text(Self.angleLabel(card))
          .foregroundStyle(Theme.ink)
          .listRowBackground(Rectangle().fill(Theme.surface))
          .accessibilityIdentifier("editor.station.cards")
      }
    } header: {
      Text("Cards")
    } footer: {
      VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
        if let attribution = store.note?.station?.attribution, !attribution.isEmpty {
          Text(attribution)
            .accessibilityIdentifier("editor.station.attribution")
        }
        if let mapCredit = store.mapCredit {
          Text(mapCredit)
            .accessibilityIdentifier("editor.station.mapCredit")
        }
      }
      .font(.meta)
      .foregroundStyle(Theme.secondaryInk)
    }
  }

  /// A location, read-only (spec 056 AC 26): name, map and position, then its cards.
  @ViewBuilder private var locationSections: some View {
    Section {
      VStack(alignment: .leading, spacing: Theme.Spacing.s) {
        Text(store.fields["name"] ?? "")
          .foregroundStyle(Theme.ink)
        Text(Geo.mapName(store.fields["map"] ?? ""))
          .foregroundStyle(Theme.secondaryInk)
          .accessibilityIdentifier("editor.location.map")
        Text(Self.positionText(store.fields["position"] ?? ""))
          .foregroundStyle(Theme.secondaryInk)
          .monospacedDigit()
          .accessibilityIdentifier("editor.location.position")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("editor.location")
      .listRowBackground(Rectangle().fill(Theme.surface))
    }
    Section("Cards") {
      ForEach(store.note?.cards ?? []) { card in
        Text(Self.locationCardLabel(card))
          .foregroundStyle(Theme.ink)
          .listRowBackground(Rectangle().fill(Theme.surface))
          .accessibilityIdentifier("editor.location.cards.\(card.prompt == ["position"] ? "name" : "place")")
      }
    }
  }

  /// A stored position ("45.7640, 4.8357") as people read it: "45.7640° N, 4.8357° E"; anything else as stored.
  static func positionText(_ position: String) -> String {
    let parts = position.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    guard parts.count == 2 else { return position }
    func degrees(_ value: Double, _ positive: String, _ negative: String) -> String {
      String(format: "%.4f° %@", abs(value), value < 0 ? negative : positive)
    }
    return "\(degrees(parts[0], "N", "S")), \(degrees(parts[1], "E", "W"))"
  }

  /// A location card as the editor lists it: "Place it" (the name asks for the spot), "Name it" (the spot asks for
  /// the name).
  static func locationCardLabel(_ card: Note.Card) -> String {
    card.prompt == ["position"] ? "Name it" : "Place it"
  }

  /// A station card's angle as the editor lists it: "Neighbours · 1", "Lines".
  static func angleLabel(_ card: Note.Card) -> String {
    card.prompt.enumerated().map { $0.offset == 0 ? $0.element.capitalized : $0.element }.joined(separator: " · ")
  }

  /// The preview is its own bare row above the URL's section, so that section keeps its rounded top.
  @ViewBuilder private var photoSection: some View {
    Section {
      CardPhoto(url: store.photoURL, style: .preview) { _ in failedPhotoURL = store.photoURL }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityIdentifier("editor.photoPreview")
    }
    Section {
      field("photo", prompt: "Photo URL")
        .keyboardType(.URL)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    } footer: {
      if failedPhotoURL != nil, failedPhotoURL == store.photoURL {
        Text("Couldn't load this photo")
          .font(.meta)
          .foregroundStyle(Theme.secondaryInk)
      }
    }
  }

  private var directionsSection: some View {
    Section {
      ForEach(store.catalog, id: \.self) { direction in
        directionRow(direction)
      }
    } header: {
      Text("Directions")
    } footer: {
      VStack(alignment: .leading, spacing: Theme.Spacing.s) {
        if store.directions.isEmpty {
          Text("Choose at least one direction")
            .accessibilityIdentifier("editor.directionsHint")
        } else if store.type == .person {
          Text("Each direction is its own card: it shows that field and asks for the rest.")
        } else {
          Text("Each direction is its own card.")
        }
        if store.saveFailed {
          Text("Couldn't save. Check your connection.")
            .accessibilityIdentifier("editor.error")
        }
      }
      .font(.meta)
      .foregroundStyle(Theme.secondaryInk)
    }
  }

  private func directionRow(_ direction: Direction) -> some View {
    let isOn = store.directions.contains(direction)
    let isUnavailable = store.state.isUnavailable(direction)
    return Button {
      store.send(.directionToggled(direction))
    } label: {
      HStack {
        Text(Self.label(direction, type: store.type, side: " → ", join: " + "))
          .foregroundStyle(isUnavailable ? Theme.secondaryInk : Theme.ink)
        Spacer(minLength: Theme.Spacing.s)
        if isOn {
          Image(systemName: "checkmark")
            .foregroundStyle(Theme.ink)
        }
      }
      .contentShape(.rect)
    }
    .disabled(isUnavailable)
    .listRowBackground(Rectangle().fill(Theme.surface))
    .accessibilityLabel(Self.label(direction, type: store.type, side: " to ", join: " and "))
    .accessibilityAddTraits(isOn ? .isSelected : [])
    .accessibilityIdentifier("editor.direction.\(Self.identifier(direction, type: store.type))")
  }

  /// "Front → Back" ("Front to Back" for VoiceOver). A catalog direction names every other field of the type, so its
  /// label and id don't change while fields are typed: "Photo → Name + Description", `photo-name+description`.
  static func label(_ direction: Direction, type: NoteType, side: String, join: String) -> String {
    [direction.prompt, answer(direction, type: type)]
      .map { $0.map(\.capitalized).joined(separator: join) }
      .joined(separator: side)
  }

  /// `<prompt>-<answer>`, fields joined by `+`.
  static func identifier(_ direction: Direction, type: NoteType) -> String {
    "\(direction.prompt.joined(separator: "+"))-\(answer(direction, type: type).joined(separator: "+"))"
  }

  private static func answer(_ direction: Direction, type: NoteType) -> [String] {
    guard type.isCatalogPrompt(direction.prompt) else { return direction.answer }
    return type.answerOrder.filter { $0 != direction.prompt[0] }
  }

  private func field(_ name: String, prompt: String) -> some View {
    TextField(
      name.capitalized,
      // The field writes its unchanged text back as the sheet goes away; sending that would reach a dismissed editor.
      text: Binding(
        get: { store.fields[name] ?? "" },
        set: { if $0 != store.fields[name] ?? "" { store.send(.fieldChanged(name, $0)) } }
      ),
      prompt: Text(prompt).foregroundStyle(Theme.secondaryInk),
      axis: .vertical
    )
    .focused($focusedField, equals: name)
    .tint(Theme.accent)
    .listRowBackground(Rectangle().fill(Theme.surface))
    .accessibilityIdentifier("editor.\(name)")
  }
}

#Preview("New card") {
  NoteEditorView(store: Store(initialState: NoteEditorFeature.State()) { NoteEditorFeature() })
}

#Preview("Station") {
  NoteEditorView(
    store: Store(initialState: NoteEditorFeature.State(note: [Note].transitFixtures[0])) { NoteEditorFeature() }
  )
}

#Preview("Station on a map") {
  NoteEditorView(
    store: Store(initialState: NoteEditorFeature.State(note: [Note].stationMapFixtures[0])) { NoteEditorFeature() }
  )
}

#Preview("Place") {
  NoteEditorView(store: Store(initialState: NoteEditorFeature.State(note: [Note].geoFixtures[0])) { NoteEditorFeature() })
}

#Preview("Edit person") {
  NoteEditorView(
    store: Store(initialState: NoteEditorFeature.State(note: [Note].fixtures[0])) { NoteEditorFeature() }
  )
}

extension NoteType {
  /// The order of a catalog direction's answer fields in its label and id (spec 014c): name before photo.
  fileprivate var answerOrder: [String] {
    switch self {
    case .basic: fields
    case .person: ["name", "photo", "description"]
    case .station, .location: fields
    }
  }
}
