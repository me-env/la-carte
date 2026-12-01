import APIClient
import Foundation

/// FSRS 6's forgetting curve: how likely a card is recalled `days` after a review at `stability` (spec 035). Display
/// only: the API decides what is due.
enum Retrievability {
  static func value(days: Double, stability: Double, decay: Double) -> Double {
    let factor = pow(0.9, -1 / decay) - 1
    return pow(1 + factor * max(days, 0) / stability, -decay)
  }
}

/// One sample of a card's line: its retrievability (0–1) at `date`.
struct CurvePoint: Equatable, Sendable {
  var date: Date
  var value: Double
}

extension CardCurve {
  /// The sawtooth in `window` (spec 035 "A card's line"): a decay before each review that has its state before, a
  /// jump to 100 % at each review, then the decay from `lastReview` to the window's end. Each segment is sampled at
  /// the window's `columns` inside it plus its two ends; whatever lies before the window is cut at its start.
  func points(in window: ClosedRange<Date>, decay: Double) -> [CurvePoint] {
    let start = window.lowerBound.timeIntervalSinceReferenceDate
    let end = window.upperBound.timeIntervalSinceReferenceDate
    let columns = (0..<Self.columns).map { start + (end - start) * Double($0) / Double(Self.columns - 1) }
    var points: [CurvePoint] = []

    func add(_ time: TimeInterval, _ value: Double) {
      let point = CurvePoint(date: Date(timeIntervalSinceReferenceDate: time), value: value)
      if time >= start, points.last != point { points.append(point) }
    }

    func segment(from review: Date, to segmentEnd: Date, stability: Double) {
      let from = review.timeIntervalSinceReferenceDate
      let to = min(segmentEnd.timeIntervalSinceReferenceDate, end)
      guard to >= start else { return }
      let first = max(from, start)
      for time in [first] + columns.filter({ $0 > first && $0 < to }) + [to] {
        add(time, Retrievability.value(days: (time - from) / 86_400, stability: stability, decay: decay))
      }
    }

    for review in reviews {
      if let stability = review.stabilityBefore, let before = review.lastReviewBefore {
        segment(from: before, to: review.reviewedAt, stability: stability)
      }
      add(review.reviewedAt.timeIntervalSinceReferenceDate, 1)
    }
    segment(from: lastReview, to: window.upperBound, stability: stability)
    return points
  }

  static let columns = 120

  /// Show all's older line: only the decay from `lastReview` to the window's end, entering at its value at the
  /// window's start if the review is earlier. `count` samples crowd toward the review (quadratic spacing), where the
  /// curve bends most, so short memories curve with few points.
  func decayPoints(in window: ClosedRange<Date>, decay: Double, samples count: Int) -> [CurvePoint] {
    precondition(count >= 2, "A line needs both ends")
    let first = max(lastReview, window.lowerBound)
    let span = window.upperBound.timeIntervalSince(first)
    return (0..<count).map { index in
      let share = Double(index) / Double(count - 1)
      let date = first + span * share * share
      let days = date.timeIntervalSince(lastReview) / 86_400
      return CurvePoint(date: date, value: Retrievability.value(days: days, stability: stability, decay: decay))
    }
  }
}

/// What the chart draws for one mode (spec 035): the window, each card's line split at now, and the y floor. Built
/// once per response, so the view does no maths while it animates.
public struct MemoryPlot: Equatable, Sendable {
  var start: Date
  var end: Date
  var now: Date
  /// The lowest value of the lines shown, at most 0.99 so the y domain never collapses.
  var low: Double
  /// The most recently reviewed card: the line the logo morphs into.
  var lead: Line
  /// Cards reviewed today (besides the lead), drawn with their history.
  var today: [Line]
  /// Show all's other cards: only their current decay.
  var older: [Line]
  /// The lead's last tooth and what precedes it, for the morph.
  var tooth: Tooth

  struct Line: Equatable, Identifiable, Sendable {
    var id: Card.ID
    /// Up to now, ending at now.
    var past: [CurvePoint]
    /// From now (the same point) to the window's end: the prediction.
    var future: [CurvePoint]

    var points: [CurvePoint] { past + future.dropFirst() }
  }

  /// The lead's line in three parts sharing their ends: `earlier` teeth, `before` (the decay that ended at its last
  /// review, empty if none is drawn) and `after` (from the last review's 100 % to the window's end).
  struct Tooth: Equatable, Sendable {
    var earlier: [CurvePoint]
    var before: [CurvePoint]
    var after: [CurvePoint]
    /// `after[nowIndex]` is now: the prediction starts there.
    var nowIndex: Int
  }

  /// Every card, drawn or not.
  var count: Int
  /// The cards drawn with their history: the lead and today's.
  var historyIDs: Set<Card.ID> { Set([lead.id] + today.map(\.id)) }

  /// The first card leads; cards in `history` (and the lead) keep their reviews, the others draw only their current
  /// decay, at most `olderLimit` of them. Nil without cards. x runs from the earliest plotted review (at most 30 days
  /// back) to 30 days ahead.
  init?(_ curves: Curves, history: Set<Card.ID>, now: Date) {
    guard let first = curves.cards.first else { return nil }
    let others = curves.cards.dropFirst()
    let todays = others.filter { history.contains($0.id) }
    let olders = Self.evenly(others.filter { !history.contains($0.id) }, upTo: Self.olderLimit).map { card in
      CardCurve(id: card.id, stability: card.stability, lastReview: card.lastReview, reviews: [])
    }
    let cards = [first] + todays + olders
    let withHistory = 1 + todays.count
    let earliest = cards.map { $0.reviews.first.map { $0.lastReviewBefore ?? $0.reviewedAt } ?? $0.lastReview }.min()
    start = max(earliest ?? now, now - Self.span)
    end = now + Self.span
    self.now = now
    count = curves.cards.count
    let window = start...end
    let lines = cards.enumerated().map { index, card in
      let points = index < withHistory
        ? card.points(in: window, decay: curves.decay)
        : card.decayPoints(in: window, decay: curves.decay, samples: Self.olderSamples)
      let atNow = CurvePoint(
        date: now,
        value: Retrievability.value(
          days: now.timeIntervalSince(card.lastReview) / 86_400, stability: card.stability, decay: curves.decay
        )
      )
      return Line(
        id: card.id, past: points.filter { $0.date < now } + [atNow], future: [atNow] + points.filter { $0.date > now }
      )
    }
    lead = lines[0]
    today = Array(lines[1..<withHistory])
    older = Array(lines[withHistory...])
    low = min(lines.flatMap { $0.past + $0.future }.map(\.value).min() ?? 1, 0.99)
    tooth = Self.tooth(lead.points, review: first.lastReview, before: first.reviews.last?.lastReviewBefore, now: now)
  }

  /// `limit` of `items` spread evenly over them (all if there are fewer). Cards come newest first, so this keeps the
  /// spread of ages.
  static func evenly<Item>(_ items: [Item], upTo limit: Int) -> [Item] {
    guard items.count > limit else { return items }
    return (0..<limit).map { items[$0 * items.count / limit] }
  }

  static let span: TimeInterval = 30 * 86_400
  /// Older lines are faint single decays: 30 samples crowded toward the review draw them smoothly.
  static let olderSamples = 30
  /// Past this many, older lines stop reading as lines and merge into a grey slab, so a large deck draws a sample.
  static let olderLimit = 150

  /// Splits the lead at its last review (`review`) and at the start of the decay before it (`before`).
  static func tooth(_ points: [CurvePoint], review: Date, before: Date?, now: Date) -> Tooth {
    let top = points.lastIndex { $0.date <= review } ?? 0
    let after = Array(points[top...])
    let nowIndex = after.lastIndex { $0.date <= now } ?? 0
    let decayStart = before.map { before in points.lastIndex { $0.date <= before } ?? 0 }
    guard let decayStart, decayStart < top else {
      return Tooth(earlier: Array(points[...top]), before: [], after: after, nowIndex: nowIndex)
    }
    return Tooth(
      earlier: Array(points[...decayStart]), before: Array(points[decayStart..<top]), after: after, nowIndex: nowIndex
    )
  }
}
