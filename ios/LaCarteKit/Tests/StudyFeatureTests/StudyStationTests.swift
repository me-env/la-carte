import APIClient
import ComposableArchitecture
import Foundation
import SwiftUI
import Testing

@testable import StudyFeature

/// Spec 039: a station card reveals in place like any card, keeps the report menu and has no inline edit (AC 23).
@MainActor
struct StudyStationTests {
  let strip = [Card].transitFixtures[0]
  let lines = [Card].transitFixtures[1]

  @Test func aStationCardIsNeverEditedInline() async {
    for card in [strip, lines] {
      #expect(!revealed(card).canEditInline)
      let store = TestStore(initialState: revealed(card)) { StudyFeature() }
      await store.send(.editRequested(.front))
      await store.send(.editRequested(.back))
    }
  }

  @Test func theReportActionOnARevealedStationCardOpensTheReportMenu() async {
    let store = TestStore(initialState: revealed(strip)) { StudyFeature() }

    await store.send(.reportActionTapped) {
      $0.isReportMenuShown = true
    }
  }

  @Test func tappingAStationCardRevealsIt() async {
    var state = revealed(strip)
    state.isRevealed = false
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.date = .constant(Date(timeIntervalSince1970: 1_000))
    }

    await store.send(.cardTapped) {
      $0.isRevealed = true
      $0.revealedAt = Date(timeIntervalSince1970: 1_000)
    }
  }

  /// A station card has no answer fields: the AI app gets the server's plain-text sides (decision 9).
  @Test func askingAboutAStationCardSendsItsPlainTextSides() {
    #expect(
      AskText.make(for: strip)
        == "This is the card 00000000-0000-0000-0000-000000000071 in the Alfred la Carte flashcard app.\n"
        + "Question: Line 1: Louvre–Rivoli · ? · Hôtel de Ville\nAnswer: Châtelet\n\n"
    )
  }

  /// A station card the server sent no strip for draws its plain-text sides; the text path would index its empty
  /// `answer` and crash.
  @Test func aStationCardWithoutAStripStillDraws() throws {
    var card = strip
    card.transit = nil
    #expect(card.text(.back) == "")
    for isRevealed in [false, true] {
      var state = revealed(card)
      state.isRevealed = isRevealed
      let view = StudyView(store: Store(initialState: state) {}).frame(width: 402, height: 874)
      #expect(try #require(ImageRenderer(content: view).cgImage).width > 0)
    }
  }

  // MARK: Spec 049

  let maps = [Card].stationMapFixtures

  /// AC 26: neither map card is edited inline; a tap reveals it like any card.
  @Test func aMapCardIsNeverEditedInline() async {
    for card in maps {
      #expect(!revealed(card).canEditInline)
      let store = TestStore(initialState: revealed(card)) { StudyFeature() }
      await store.send(.editRequested(.front))
      await store.send(.editRequested(.back))
    }
  }

  /// AC 26: the menu's map-data row shows on a map card only, front or revealed.
  @Test func onlyAMapCardOffersItsMapData() {
    var state = revealed(maps[1])
    state.isRevealed = false
    #expect(state.mapAttribution?.hasPrefix("Map data © OpenStreetMap contributors (ODbL).") == true)
    #expect(revealed(maps[0]).mapAttribution == maps[0].transit?.map?.attribution)
    #expect(revealed(strip).mapAttribution == nil)
    #expect(revealed(lines).mapAttribution == nil)
  }

  /// AC 26: choosing the map-data row closes the menu and opens OpenStreetMap's copyright page.
  @Test func theMapDataRowOpensTheCopyrightPage() async {
    let opened = LockIsolated<[URL]>([])
    var state = revealed(maps[0])
    state.isReportMenuShown = true
    let store = TestStore(initialState: state) {
      StudyFeature()
    } withDependencies: {
      $0.openURL = OpenURLEffect { url in
        opened.withValue { $0.append(url) }
        return true
      }
    }

    await store.send(.mapCreditTapped) {
      $0.isReportMenuShown = false
    }
    await store.finish()
    #expect(opened.value == [URL(string: "https://www.openstreetmap.org/copyright")!])
  }

  /// Both map faces render in the real Study screen (front and revealed, each ask).
  @Test func mapCardsDraw() throws {
    for card in maps {
      for isRevealed in [false, true] {
        var state = revealed(card)
        state.isRevealed = isRevealed
        let view = StudyView(store: Store(initialState: state) {}).frame(width: 402, height: 874)
        #expect(try #require(ImageRenderer(content: view).cgImage).width > 0)
      }
    }
  }

  private func revealed(_ card: Card) -> StudyFeature.State {
    var state = StudyFeature.State()
    state.cards = [card]
    state.phase = .studying
    state.isRevealed = true
    // A zoomable map card's network map is already here (spec 052), so no action fetches it.
    if let version = card.transit?.map?.zoom?.version { state.networkMaps[version] = .parisFixture }
    return state
  }
}
