import APIClient
import Foundation
import Testing

@testable import CurvesFeature

/// Spec 035 #6, #7, #12: the forgetting curve, each card's sawtooth and what the chart draws per mode.
struct MemoryPlotTests {
  let now = Date(timeIntervalSince1970: 1_796_000_000)
  let day: TimeInterval = 86_400
  let decay = 0.1542

  func r(_ days: Double, _ stability: Double) -> Double {
    Retrievability.value(days: days, stability: stability, decay: decay)
  }

  @Test(arguments: [(3.0, 3.0, 0.900000), (3, 10, 0.799507), (0.5, 30, 0.532120), (20, 30, 0.869825)])
  func retrievabilityMatchesTheLibrary(stability: Double, days: Double, expected: Double) {
    #expect(abs(r(days, stability) - expected) < 1e-6)
  }

  @Test func retrievabilityUsesTheAPIsDecay() {
    #expect(abs(Retrievability.value(days: 3, stability: 3, decay: 0.5) - 0.9) < 1e-9)
    #expect(abs(Retrievability.value(days: 10, stability: 3, decay: 0.5) - r(10, 3)) > 1e-3)
  }

  @Test func pointsBuildTheSawtoothClippedToTheWindow() throws {
    let window = (now - 30 * day)...(now + 30 * day)
    let curve = CardCurve(
      id: UUID(), stability: 1.5, lastReview: now - 5 * day,
      reviews: [
        CurveReview(reviewedAt: now - 20 * day, rating: .good, stabilityBefore: 3, lastReviewBefore: now - 35 * day),
        CurveReview(reviewedAt: now - 5 * day, rating: .again, stabilityBefore: 6, lastReviewBefore: now - 20 * day),
      ]
    )
    let points = curve.points(in: window, decay: decay)

    #expect(points.first == CurvePoint(date: window.lowerBound, value: r(5, 3)))
    #expect(points.last == CurvePoint(date: window.upperBound, value: r(35, 1.5)))
    let firstJump = try #require(points.firstIndex { $0.date == now - 20 * day })
    #expect(points[firstJump] == CurvePoint(date: now - 20 * day, value: r(15, 3)))
    #expect(points[firstJump + 1] == CurvePoint(date: now - 20 * day, value: 1))
    let lastJump = try #require(points.firstIndex { $0.date == now - 5 * day })
    #expect(points[lastJump] == CurvePoint(date: now - 5 * day, value: r(15, 6)))
    #expect(points[lastJump + 1] == CurvePoint(date: now - 5 * day, value: 1))
    #expect(zip(points, points.dropFirst()).allSatisfy { $0.date <= $1.date })
    #expect(points.count <= 120 + 2 * (curve.reviews.count + 1))
    #expect(points.count > 100)
  }

  @Test func aReviewWithoutItsStateBeforeStartsTheLineAt100Percent() {
    let curve = CardCurve(
      id: UUID(), stability: 2.3, lastReview: now - 3 * day,
      reviews: [CurveReview(reviewedAt: now - 3 * day, rating: .good)]
    )
    let points = curve.points(in: (now - 30 * day)...(now + 30 * day), decay: decay)
    #expect(points.first == CurvePoint(date: now - 3 * day, value: 1))
    #expect(points.count <= 120 + 2 * 2)
  }

  @Test func todaysPlotLeadsWithTheFirstCardAndSplitsAtNow() throws {
    let curves = Curves(decay: decay, cards: [lead, card(2, reviewed: now - 3600)])
    let plot = try #require(MemoryPlot(curves, history: Set(curves.cards.map(\.id)), now: now))

    #expect(plot.lead.id == lead.id)
    #expect(plot.today.map(\.id) == [curves.cards[1].id])
    #expect(plot.older.isEmpty)
    #expect(plot.start == now - 9 * day)
    #expect(plot.end == now + 30 * day)
    #expect(plot.lead.past.last == CurvePoint(date: now, value: r(600 / day, 3.4)))
    #expect(plot.lead.future.first == plot.lead.past.last)
    #expect(plot.lead.future.allSatisfy { $0.date >= now })
    #expect(plot.low == (plot.lead.points + plot.today[0].points).map(\.value).min())
    #expect(plot.count == 2)
  }

  @Test func showAllDrawsOlderCardsOnlyFromTheirLastReview() throws {
    let older = card(3, reviewed: now - 20 * day, history: true)
    let curves = Curves(decay: decay, cards: [lead, older])
    let plot = try #require(MemoryPlot(curves, history: [lead.id], now: now))

    #expect(plot.today.isEmpty)
    #expect(plot.older.map(\.id) == [older.id])
    #expect(plot.older[0].past.first == CurvePoint(date: now - 20 * day, value: 1))
    #expect(plot.start == now - 20 * day)
  }

  @Test func anOlderCardReviewedBeforeTheWindowEntersAtItsValueThere() throws {
    let older = card(3, reviewed: now - 40 * day, history: true)
    let plot = try #require(MemoryPlot(Curves(decay: decay, cards: [lead, older]), history: [lead.id], now: now))

    #expect(plot.start == now - 30 * day)
    #expect(plot.older[0].past.first == CurvePoint(date: now - 30 * day, value: r(10, older.stability)))
  }

  @Test func olderLinesCrowdTheirSamplesTowardTheReview() throws {
    let older = card(3, reviewed: now - 10 * day, history: false)
    let points = older.decayPoints(in: (now - 10 * day)...(now + 30 * day), decay: decay, samples: 30)

    #expect(points.count == 30)
    #expect(points.first == CurvePoint(date: now - 10 * day, value: 1))
    #expect(points.last?.date == now + 30 * day)
    let gaps = zip(points.dropFirst(), points).map { $0.date.timeIntervalSince($1.date) }
    #expect(try #require(gaps.first) * 10 < #require(gaps.last))
  }

  @Test func aLargeDeckDrawsAnEvenSampleOfItsOlderLinesButCountsEveryCard() throws {
    let lead = card(0, reviewed: now - 600)
    let olders = (1...600).map { card($0, reviewed: now - Double($0) * 3_600) }
    let plot = try #require(MemoryPlot(Curves(decay: decay, cards: [lead] + olders), history: [], now: now))

    #expect(plot.count == 601)
    #expect(plot.older.map(\.id) == stride(from: 0, to: 600, by: 4).map { olders[$0].id })
  }

  @Test func theLowestValueNeverRisesAbove99Percent() throws {
    let steady = CardCurve(
      id: UUID(), stability: 1_000_000, lastReview: now, reviews: [CurveReview(reviewedAt: now, rating: .easy)]
    )
    let plot = try #require(MemoryPlot(Curves(decay: decay, cards: [steady]), history: [], now: now))
    #expect(plot.low == 0.99)
  }

  @Test func aFirstDayChartLeavesTheStartUnlabelledSoNowHasTheLeftEdge() throws {
    let firstSeen = card(1, reviewed: now - 600)
    let plot = try #require(MemoryPlot(Curves(decay: decay, cards: [firstSeen]), history: [firstSeen.id], now: now))
    let scale = MemoryChart.Scale(plot)

    #expect(plot.start == now - 600)
    #expect(!scale.showsStartLabel(now: plot.now))
  }

  @Test func theStartIsLabelledOnceNowIsAQuarterIn() throws {
    let reviewed = card(1, reviewed: now - 600, history: true)
    let plot = try #require(MemoryPlot(Curves(decay: decay, cards: [reviewed]), history: [reviewed.id], now: now))

    #expect(plot.start == now - 600 - 25 * day)
    #expect(MemoryChart.Scale(plot).showsStartLabel(now: plot.now))
  }

  /// Show all / Show today ease this between the two plots (AC 13): the older layer fades with it.
  @Test func theScaleCarriesEachModesDomainsAndOlderOpacity() throws {
    let older = card(3, reviewed: now - 20 * day)
    let today = try #require(MemoryPlot(Curves(decay: decay, cards: [lead]), history: [lead.id], now: now))
    let all = try #require(MemoryPlot(Curves(decay: decay, cards: [lead, older]), history: [lead.id], now: now))
    let todayScale = MemoryChart.Scale(today)
    let allScale = MemoryChart.Scale(all)

    #expect(todayScale.start == (now - 9 * day).timeIntervalSinceReferenceDate)
    #expect(allScale.start == (now - 20 * day).timeIntervalSinceReferenceDate)
    #expect(todayScale.end == allScale.end)
    #expect(todayScale.low == today.low)
    #expect(allScale.low == all.low)
    #expect(todayScale.olderOpacity == 0)
    #expect(allScale.olderOpacity == 1)
  }

  @Test func noCardsNoPlot() {
    #expect(MemoryPlot(Curves(decay: decay, cards: []), history: [], now: now) == nil)
  }

  @Test func theToothSplitsTheLeadAtItsLastReview() throws {
    let plot = try #require(MemoryPlot(Curves(decay: decay, cards: [lead]), history: [], now: now))
    let tooth = plot.tooth

    #expect(tooth.before.first == CurvePoint(date: now - 2.2 * day, value: 1))
    #expect(tooth.before.last?.date == now - 600)
    #expect(abs((tooth.before.last?.value ?? 0) - r(2.2 - 600 / day, 1.1)) < 1e-12)
    #expect(tooth.after.first == CurvePoint(date: now - 600, value: 1))
    #expect(tooth.after.last?.date == plot.end)
    #expect(tooth.after[tooth.nowIndex].date == now)
    #expect(tooth.earlier.last == tooth.before.first)
    #expect(tooth.earlier + tooth.before.dropFirst() + tooth.after == plot.lead.points)
  }

  /// Seen 9 days ago, lapsed 2.2 days ago, reviewed again 10 minutes ago.
  var lead: CardCurve {
    CardCurve(
      id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, stability: 3.4, lastReview: now - 600,
      reviews: [
        CurveReview(reviewedAt: now - 9 * day, rating: .good),
        CurveReview(reviewedAt: now - 6.5 * day, rating: .good, stabilityBefore: 2.3, lastReviewBefore: now - 9 * day),
        CurveReview(reviewedAt: now - 2.2 * day, rating: .again, stabilityBefore: 4.9, lastReviewBefore: now - 6.5 * day),
        CurveReview(reviewedAt: now - 600, rating: .good, stabilityBefore: 1.1, lastReviewBefore: now - 2.2 * day),
      ]
    )
  }

  func card(_ n: Int, reviewed: Date, history: Bool = false) -> CardCurve {
    CardCurve(
      id: UUID(uuidString: "00000000-0000-0000-0000-\(String(format: "%012d", n))")!, stability: 2.3, lastReview: reviewed,
      reviews: history
        ? [
          CurveReview(reviewedAt: reviewed - 25 * day, rating: .good),
          CurveReview(reviewedAt: reviewed, rating: .good, stabilityBefore: 2.3, lastReviewBefore: reviewed - 25 * day),
        ]
        : [CurveReview(reviewedAt: reviewed, rating: .good)]
    )
  }
}
