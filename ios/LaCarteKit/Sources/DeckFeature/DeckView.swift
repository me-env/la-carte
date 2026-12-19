import APIClient
import ComposableArchitecture
import DesignSystem
import NoteEditorFeature
import SettingsFeature
import SwiftUI

public struct DeckView: View {
  @Bindable var store: StoreOf<DeckFeature>
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  public init(store: StoreOf<DeckFeature>) {
    self.store = store
  }

  public var body: some View {
    NavigationStack { navigationContent }
      .sensoryFeedback(.impact(weight: .light), trigger: store.deletions)
      .sensoryFeedback(.error, trigger: store.phase, condition: Self.isErrorPhase)
      .onAppear { store.send(.onAppear) }
      .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in store.send(.scenePhaseChanged(phase)) }
      .sheet(item: editorStore) { (editorStore: StoreOf<NoteEditorFeature>) in
        NoteEditorView(store: editorStore)
      }
      .sheet(item: settingsStore) { (settingsStore: StoreOf<SettingsFeature>) in
        SettingsView(store: settingsStore)
      }
  }

  private var editorStore: Binding<StoreOf<NoteEditorFeature>?> {
    $store.scope(\.$destination, action: \.destination).editor
  }

  private var settingsStore: Binding<StoreOf<SettingsFeature>?> {
    $store.scope(\.$destination, action: \.destination).settings
  }

  /// The scope bar's segments in order (spec 045): All, then one per note type.
  private let scopes: [NoteType?] = [nil] + NoteType.allCases

  private var navigationContent: some View {
    content
      // Rows, menus and swipe-delete keep the system tint; the search cursor's pink is `Theme.tintSearchFields()`.
      .tint(Color?.none)
      .background(Theme.background)
      // No pull-to-refresh (spec 018): a short list or a message doesn't bounce.
      .scrollBounceBehavior(.basedOnSize)
      .navigationTitle("Cards")
      .toolbar { toolbar }
      .searchable(
        text: $store.query,
        isPresented: $store.isSearching,
        placement: .navigationBarDrawer(displayMode: .always),
        prompt: "Search"
      )
      .searchScopes($store.filter, activation: .onSearchPresentation) {
        ForEach(scopes, id: \.self) { filter in
          Text(filter?.filterName ?? "All").tag(filter)
        }
      }
      .background(ScopeBarSelection(index: scopes.firstIndex(of: store.filter) ?? 0))
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Button("Settings", systemImage: "gearshape") { store.send(.settingsButtonTapped) }
        .tint(Theme.ink)
        .accessibilityIdentifier("deck.settings")
    }
    ToolbarItem(placement: .primaryAction) {
      Button("Add card", systemImage: "plus") { store.send(.addButtonTapped) }
        .tint(Theme.ink)
        .accessibilityIdentifier("deck.add")
    }
  }

  private static func isErrorPhase(_ old: DeckFeature.State.Phase, _ new: DeckFeature.State.Phase) -> Bool {
    new == .offline || new == .unauthorized
  }

  /// The list stays in place under a message or the spinner, so closing a search never swaps views mid-animation.
  /// Rows, message, spinner and the top margin change in one step, outside the search bar's own animation (spec 058).
  private var content: some View {
    list
      .overlay {
        if store.phase == .loading {
          ProgressView()
            .accessibilityIdentifier("deck.loading")
        } else if let message = store.message {
          messageView(message)
        }
      }
      .animation(nil, value: store.query)
      .animation(nil, value: store.isSearching)
      .animation(nil, value: store.phase)
      .animation(nil, value: store.message)
  }

  // In a scroll view so the message can still scroll at large text sizes.
  private func messageView(_ message: DeckFeature.State.Message) -> some View {
    ScrollView {
      Group {
        if message == .noMatches {
          ContentUnavailableView.search(text: store.query)
        } else {
          unavailable(message)
        }
      }
      .padding(.horizontal, Theme.Spacing.m)
      .frame(maxWidth: .infinity)
      .containerRelativeFrame(.vertical)
    }
    .scrollDismissesKeyboard(.immediately)
  }

  private var list: some View {
    List {
      ForEach(store.notes) { (note: Note) in
        listRow(note)
      }
    }
    .listStyle(.plain)
    // The first card sits `Spacing.m` under the search field or the scope bar, as far as from the screen edge
    // (spec 058).
    .contentMargins(
      .top, Theme.Spacing.m - Self.rowInsets.top - (store.isSearching ? 0 : Self.idleFieldSpace), for: .scrollContent
    )
    .scrollContentBackground(.hidden)
    .scrollDismissesKeyboard(.immediately)
  }

  private func listRow(_ note: Note) -> some View {
    row(note)
      // The lifted preview is the row's own rounded card, not the list cell around it.
      .contentShape(.contextMenuPreview, .rect(cornerRadius: Theme.Radius.row))
      .listRowInsets(Self.rowInsets)
      .listRowSeparator(.hidden)
      .listRowBackground(Rectangle().fill(Theme.background))
      .swipeActions(edge: .trailing) {
        Button("Delete", role: .destructive) { delete(note) }
          .accessibilityIdentifier("deck.row.\(note.id).delete")
      }
      .contextMenu {
        Button("Edit", systemImage: "pencil") { store.send(.rowTapped(note.id)) }
          .accessibilityIdentifier("deck.row.\(note.id).edit")
        Button("Delete", systemImage: "trash", role: .destructive) { delete(note) }
          .accessibilityIdentifier("deck.row.\(note.id).contextDelete")
      }
  }

  /// The system's own space under the idle search field; the scope bar has none.
  private static let idleFieldSpace: CGFloat = 10

  private static let rowInsets = EdgeInsets(
    top: Theme.Spacing.s / 2, leading: Theme.Spacing.m,
    bottom: Theme.Spacing.s / 2, trailing: Theme.Spacing.m
  )

  private func unavailable(_ message: DeckFeature.State.Message) -> some View {
    ContentUnavailableView {
      Label {
        Text(message.title)
          .accessibilityIdentifier("deck.message")
      } icon: {
        Image(systemName: message.systemImage)
      }
    } description: {
      if let detail = message.detail {
        Text(detail)
          .accessibilityIdentifier("deck.detail")
      }
    } actions: {
      switch message {
      case .offline:
        CircleIconButton("arrow.clockwise", accessibilityLabel: "Retry") {
          store.send(.retryButtonTapped)
        }
        .accessibilityIdentifier("deck.retry")
      case .noneOfType:
        showAllButton("Show All", id: "deck.filter.showAll")
      case .noFilteredMatches:
        showAllButton("Search All Cards", id: "deck.filter.searchAll")
      case .noCards, .noMatches, .signedOut:
        EmptyView()
      }
    }
  }

  private func showAllButton(_ title: String, id: String) -> some View {
    Button(title) { store.send(.showAllButtonTapped) }
      .tint(Theme.ink)
      .accessibilityIdentifier(id)
  }

  private func delete(_ note: Note) {
    withAnimation(.easeInOut(duration: 0.25)) {
      _ = store.send(.rowSwipedToDelete(note.id))
    }
  }

  private func row(_ note: Note) -> some View {
    Button {
      store.send(.rowTapped(note.id))
    } label: {
      HStack(alignment: dynamicTypeSize.isAccessibilitySize ? .top : .center, spacing: Theme.Spacing.m) {
        if note.type == .person {
          CardPhoto(url: note.photoURL, style: .thumbnail)
            .accessibilityIdentifier("deck.row.\(note.id).photo")
        }
        VStack(alignment: .leading, spacing: Theme.Spacing.s / 2) {
          HStack(spacing: Theme.Spacing.s) {
            Text(note.queueLabel(now: .now, calendar: .current))
              .accessibilityIdentifier("deck.row.\(note.id).due")
            Spacer(minLength: 0)
            if let stateText = note.stateText {
              Text(stateText)
                .accessibilityIdentifier("deck.row.\(note.id).state")
            }
          }
          .font(.meta)
          .foregroundStyle(Theme.secondaryInk)
          Text(note.title)
            .foregroundStyle(Theme.ink)
          Text(note.subtitle)
            .foregroundStyle(Theme.secondaryInk)
        }
        .font(.body)
        .lineLimit(1)
      }
      .padding(Theme.Spacing.m)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Theme.surface, in: .rect(cornerRadius: Theme.Radius.row))
    }
    .buttonStyle(.plain)
    // The button's own id: without it, it takes the id of its only identified leaf (photo or due).
    .accessibilityIdentifier("deck.row.\(note.id)")
    // `.contain` keeps the due/state texts queryable by UI tests inside the tappable row.
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("deck.row.\(note.id)")
  }
}

/// Works around FB10558881: SwiftUI never shows a scope picked in code (Show All, Search All Cards) in the system scope
/// bar, which keeps the old segment selected and ignores a tap on it. Setting the index in code fires no delegate call.
/// A no-op when no ancestor owns a search controller. Once FB10558881 is fixed, delete this struct and its `.background`.
private struct ScopeBarSelection: UIViewControllerRepresentable {
  let index: Int

  func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

  func updateUIViewController(_ controller: UIViewController, context: Context) {
    var ancestor = controller.parent
    while let viewController = ancestor, viewController.navigationItem.searchController == nil {
      ancestor = viewController.parent
    }
    guard let searchBar = ancestor?.navigationItem.searchController?.searchBar,
      searchBar.selectedScopeButtonIndex != index
    else { return }
    searchBar.selectedScopeButtonIndex = index
  }
}

#Preview("Deck") {
  DeckView(store: Store(initialState: DeckFeature.State()) { DeckFeature() } withDependencies: {
    $0.apiClient = .inMemory(notes: .fixtures)
  })
}

#Preview("Filtered, none of the type") {
  var state = DeckFeature.State()
  state.filter = .station
  return DeckView(store: Store(initialState: state) { DeckFeature() } withDependencies: {
    $0.apiClient = .inMemory(notes: .fixtures)
  })
}

#Preview("Not set up") {
  DeckView(store: Store(initialState: DeckFeature.State()) { DeckFeature() } withDependencies: {
    $0.apiClient.isConfigured = { false }
  })
}

#Preview("Offline") {
  DeckView(store: Store(initialState: DeckFeature.State()) { DeckFeature() } withDependencies: {
    $0.apiClient.notes = { _, _ in throw URLError(.notConnectedToInternet) }
  })
}

#Preview("Loading") {
  DeckView(store: Store(initialState: DeckFeature.State()) { DeckFeature() } withDependencies: {
    $0.apiClient.notes = { _, _ in try await Task.never() }
  })
}

#Preview("Empty deck") {
  DeckView(store: Store(initialState: DeckFeature.State()) { DeckFeature() } withDependencies: {
    $0.apiClient = .inMemory(cards: [])
  })
}
