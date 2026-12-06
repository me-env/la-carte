import APIClient
import Testing

/// Spec 047: the widget's status is Study's counter, from `/stats` alone (AC 2-5).
struct DeckStatusTests {
  static func stats(
    total: Int = 100, due: Int, atRisk: (Int, Int) = (0, 0), reviews: (Int, Int) = (0, 0), newToday: Int = 0,
    dueNew: Int = 0
  ) -> DeckStats {
    DeckStats(
      total: total, due: due, new: dueNew, reviewedToday: 0, nextDue: nil, newToday: newToday, milestone: 15,
      dueNew: dueNew, atRiskTotal: atRisk.1, atRiskDone: atRisk.0, reviewsTotal: reviews.1, reviewsDone: reviews.0
    )
  }

  /// The user's report (AC 2), 021's five mockup states (AC 3) and every step done with cards still due (AC 4 row d).
  static let counted: [(stats: DeckStats, status: DeckStatus)] = [
    (stats(due: 16, reviews: (1, 9), dueNew: 8), .count(8, unit: "to review")),
    (stats(due: 86, atRisk: (6, 14), reviews: (6, 52), dueNew: 40), .count(8, unit: "at risk")),
    (stats(due: 62, atRisk: (14, 14), reviews: (30, 52), dueNew: 40), .count(22, unit: "to review")),
    (stats(due: 40, atRisk: (14, 14), reviews: (52, 52), newToday: 9, dueNew: 40), .count(6, unit: "new")),
    (stats(due: 30, atRisk: (14, 14), reviews: (52, 52), newToday: 49, dueNew: 30), .count(11, unit: "new")),
    (stats(due: 8, reviews: (12, 20)), .count(8, unit: "to review")),
    (stats(due: 3, reviews: (5, 5)), .count(3, unit: "to review")),
  ]

  @Test(arguments: counted.indices)
  func statusIsStudysCounter(_ index: Int) {
    let (stats, status) = Self.counted[index]
    #expect(stats.status == status)
  }

  @Test func noCardsIsEmpty() {
    #expect(Self.stats(total: 0, due: 0).status == .empty)
  }

  /// A step left open by a buried card: Study is caught up and hides its counter, so the widget is too.
  @Test func nothingDueIsCaughtUpEvenWithAnOpenStep() {
    #expect(Self.stats(due: 0, atRisk: (13, 14)).status == .caughtUp)
  }

  /// AC 5: Study's top bar (`ladder?.counter ?? (cards in the batch, "to review")`, with a batch of `due` cards) says
  /// what the widget says.
  @Test(arguments: counted.indices)
  func studysTopBarMatchesTheWidget(_ index: Int) {
    let stats = Self.counted[index].stats
    let study = Ladder(stats: stats).counter ?? (stats.due, "to review")
    guard case let .count(count, unit) = stats.status else {
      Issue.record("expected a count")
      return
    }
    #expect(study.count == count)
    #expect(study.unit == unit)
  }
}
