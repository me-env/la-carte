import APIClient
import CoreGraphics
import SwiftUI
import Testing

@testable import DesignSystem

/// Spec 065: on a zoomable map the labels are laid out once per zoom bucket, in map coordinates, so a pan moves them
/// exactly with their points; the reveal framing's bucket is laid out at its zoom, as a start's is.
@MainActor
struct FixedMapLabelsTests {
  typealias Viewport = PlaceMap.Viewport
  typealias Labels = PlaceMap.Labels

  static let map = NetworkMap.parisFixture
  static let measure = StationMap.Layout.Measure.system(.large)
  /// An iPhone 17 Pro's place map slot (spec 061 N12).
  static let phone = Viewport(size: CGSize(width: 402, height: 468), insets: Theme.Station.mapCardFades)

  static func index(_ name: String) -> Int {
    map.stations.firstIndex { $0.name == name }!
  }

  static func unit(_ name: String) -> CGPoint {
    let station = map.stations[index(name)]
    return CGPoint(x: station.x, y: station.y)
  }

  /// A revealed place card's labels at `view`, settled on the reveal framing `settled`.
  static func revealed(_ view: Viewport, settled: Viewport, answer: String, pick: String?) -> Labels {
    PlaceMap.drawnLabels(
      map, layout: view.labelLayout(start: settled), target: nil, names: [], answer: index(answer),
      pick: pick.map(index), hidden: [], roundels: [], measure: measure
    )
  }

  /// Châtelet revealed alone at 4× on the phone: the framing keeps the zoom and centres it.
  static let fourX = Viewport(size: phone.size, insets: phone.insets, zoom: 4).framing(
    answer: map.stations[index("Châtelet")], pick: nil
  )

  static func boxes(_ labels: Labels, in viewport: Viewport) -> [CGRect] {
    ([labels.answer, labels.pick].compactMap(\.self) + labels.names).map { $0.box(in: viewport) }
      + labels.places.flatMap { $0.boxes(in: viewport) }
  }

  static let pans = [CGSize(width: 120, height: 0), CGSize(width: -120, height: 0), CGSize(width: 0, height: 120), CGSize(width: 0, height: -120)]

  /// AC 1: the layout takes the zoom bucket: two views at one zoom and different centres lay out identical labels.
  @Test func twoCentresAtOneZoomGiveIdenticalLabels() {
    var a = Self.phone
    a.zoom = 6
    a.center = Self.unit("Châtelet")
    var b = a
    b.center = Self.unit("Nation")
    #expect(a.labelLayout(start: Self.fourX) == b.labelLayout(start: Self.fourX))
    let labelsA = Self.revealed(a, settled: Self.fourX, answer: "Châtelet", pick: nil)
    #expect(!labelsA.places.isEmpty)
    #expect(labelsA == Self.revealed(b, settled: Self.fourX, answer: "Châtelet", pick: nil))
  }

  /// AC 2, 3 (and spec 066 AC 10): on a place card at 4×, a 120 pt pan in any direction moves every landmark marker,
  /// landmark name and revealed name by exactly the pan, keeps its side and removes none; some lie across the frame's
  /// edge and are kept.
  @Test func aPanMovesEveryLabelByExactlyThePan() {
    let start = Self.fourX
    #expect(start.zoom == 4)
    let labels = Self.revealed(start, settled: start, answer: "Châtelet", pick: nil)
    #expect(labels.answer != nil && labels.places.count >= 3)
    let before = Self.boxes(labels, in: start)
    let frame = CGRect(origin: .zero, size: start.size)
    var across = 0
    for pan in Self.pans {
      let moved = start.panned(by: pan)
      #expect(abs((start.center.x - moved.center.x) * start.scale - pan.width) < 1e-9, "unclamped \(pan)")
      #expect(abs((start.center.y - moved.center.y) * start.scale - pan.height) < 1e-9, "unclamped \(pan)")
      let after = Self.revealed(moved, settled: start, answer: "Châtelet", pick: nil)
      #expect(after == labels, "\(pan)")
      for (a, b) in zip(before, Self.boxes(after, in: moved)) {
        #expect(abs(b.minX - a.minX - pan.width) <= 0.5 && abs(b.minY - a.minY - pan.height) <= 0.5)
      }
      across += Self.boxes(after, in: moved).filter { frame.intersects($0) && !frame.contains($0) }.count
    }
    #expect(across > 0, "no label crossed the frame's edge")
  }

  /// AC 4: a station map card's offered names at the start view are the same, on the same sides, with the target
  /// panned to each of the four edges at the same zoom.
  @Test func offeredNamesStayPutWhileTheTargetPansToEachEdge() {
    let card = StationMapZoomTests.chatelet
    let start = StationMapZoomTests.start(card, CGSize(width: 402, height: 340))
    let served = StationMapZoomTests.served(card, start).map { PlaceMap.PlaceLabel(name: "", box: $0, in: start) }
    func labels(_ view: Viewport) -> Labels {
      PlaceMap.drawnLabels(
        Self.map, layout: view.labelLayout(start: start), target: Self.index("Châtelet"),
        names: card.stations.dropFirst().compactMap(\.name).map(Self.index), answer: nil, pick: nil,
        hidden: card.zoom?.hiddenPlaces ?? [], roundels: served, measure: Self.measure
      )
    }
    let atStart = labels(start)
    #expect(atStart.names.count >= 5)
    let target = start.point(Self.unit("Châtelet").x, Self.unit("Châtelet").y)
    let edges = [
      CGSize(width: -target.x, height: 0), CGSize(width: start.size.width - target.x, height: 0),
      CGSize(width: 0, height: -target.y), CGSize(width: 0, height: start.size.height - target.y),
    ]
    for pan in edges {
      var moved = start
      moved.center.x -= pan.width / start.scale
      moved.center.y -= pan.height / start.scale
      #expect(labels(moved) == atStart, "\(pan)")
    }
  }

  /// Manager's amendment: the bucket holding the card's start view is laid out at the start's zoom, so the start keeps
  /// every name it has room for; the other buckets at their lowest zoom.
  @Test func theStartBucketIsLaidOutAtTheStartZoom() {
    let start = StationMapZoomTests.start(StationMapZoomTests.chatelet, CGSize(width: 340, height: 340))
    #expect(start.labelLayout(start: start).zoom == start.zoom)
    let pinched = start.zoomed(by: 0.9, at: CGPoint(x: 170, y: 170))
    #expect(GeoShape.zoomBucket(pinched.zoom) == GeoShape.zoomBucket(start.zoom))
    #expect(pinched.labelLayout(start: start) == start.labelLayout(start: start))
    let out = start.zoomed(by: 0.6, at: CGPoint(x: 170, y: 170))
    #expect(out.labelLayout(start: start) == out.labelLayout())
    #expect(abs(out.labelLayout().zoom - GeoShape.zoomBucket(out.zoom) * pow(2, -0.25)) < 1e-12)
  }

  static let nearMiss = phone.framing(
    answer: map.stations[index("Châtelet")], pick: map.stations[index("Les Halles")]
  )

  /// AC 5 (manager's decision): the reveal framing's bucket is laid out at its zoom; the answer's and the pick's sides
  /// survive any pan and any pinch within it.
  @Test func revealedNamesKeepTheirSidesWithinTheRevealBucket() throws {
    let settled = Self.nearMiss
    #expect(settled.labelLayout(start: settled).zoom == settled.zoom)
    let labels = Self.revealed(settled, settled: settled, answer: "Châtelet", pick: "Les Halles")
    let answer = try #require(labels.answer), pick = try #require(labels.pick)
    #expect(answer.anchor == Self.unit("Châtelet") && pick.anchor == Self.unit("Les Halles"))
    let middle = CGPoint(x: 201, y: 234)
    let pinches = [0.9, 0.95, 1.05, 1.1].map { settled.zoomed(by: $0, at: middle) }.filter {
      GeoShape.zoomBucket($0.zoom) == GeoShape.zoomBucket(settled.zoom)
    }
    #expect(pinches.count >= 2)
    for view in Self.pans.map({ settled.panned(by: $0) }) + pinches {
      let after = Self.revealed(view, settled: settled, answer: "Châtelet", pick: "Les Halles")
      #expect(after == labels, "zoom \(view.zoom)")
    }
  }

  /// Manager's decision: zoomed out of the reveal framing bucket by bucket down to 1×, each bucket lays the revealed
  /// names out again, so the answer's and the pick's never overlap, at the bucket's lowest zoom or where the pinch
  /// stops.
  @Test func zoomingOutOfTheRevealRelaysTheNames() throws {
    let settled = Self.nearMiss
    #expect(settled.zoom >= 8)
    let middle = CGPoint(x: 201, y: 234)
    var view = settled
    var buckets: Set<CGFloat> = []
    while view.zoom > 1 {
      view = view.zoomed(by: pow(2, -0.5), at: middle)
      var lowest = view
      lowest.zoom = max(view.labelLayout(start: settled).zoom, 1)
      for view in [view, lowest] {
        buckets.insert(GeoShape.zoomBucket(view.zoom))
        let labels = Self.revealed(view, settled: settled, answer: "Châtelet", pick: "Les Halles")
        let answer = try #require(labels.answer?.box(in: view)), pick = try #require(labels.pick?.box(in: view))
        #expect(!StationMap.overlaps(answer, pick), "zoom \(view.zoom)")
      }
    }
    #expect(buckets.count >= 4)
  }

  /// AC 6: a pinch within one bucket keeps the layout (labels move with their points); crossing a bucket lays them out
  /// again.
  @Test func aPinchWithinABucketKeepsTheLayout() {
    let start = Self.fourX
    let labels = Self.revealed(start, settled: start, answer: "Châtelet", pick: nil)
    let middle = CGPoint(x: 201, y: 234)
    for factor in [0.85, 0.9, 1.1, 1.18] {
      let pinched = start.zoomed(by: factor, at: middle)
      #expect(GeoShape.zoomBucket(pinched.zoom) == 4, "\(pinched.zoom)")
      #expect(pinched.labelLayout() == start.labelLayout())
      #expect(Self.revealed(pinched, settled: start, answer: "Châtelet", pick: nil) == labels)
      for place in labels.places {
        let point = pinched.point(place.anchor.x, place.anchor.y)
        let marker = place.marker(in: pinched)
        #expect(abs(marker.midX - point.x) < 1e-9 && abs(marker.midY - point.y) < 1e-9)
        #expect(marker.width == Theme.Station.placeLandmark)
      }
    }
    let next = start.zoomed(by: 1.25, at: middle)
    #expect(GeoShape.zoomBucket(next.zoom) != 4 && next.labelLayout() != start.labelLayout())
    // The layout view is the bucket's lowest zoom, centred.
    #expect(abs(start.labelLayout().zoom - 4 * pow(2, -0.25)) < 1e-12 && start.labelLayout().center == .zero)
  }

  /// AC 7: laid out at the bucket's lowest zoom, labels clear each other at every zoom of the bucket, and landmark
  /// names the dots (markers lie under them, spec 066).
  @Test(arguments: [4.0, 5.66, 8, 11.3])
  func labelsClearEachOtherAcrossTheBucket(_ bucket: Double) {
    var settled = Self.phone
    settled.zoom = bucket * pow(2, -0.25)
    settled.center = Self.unit("Châtelet")
    for factor in [pow(2, -0.25), 1, pow(2, 0.249)] {
      var view = settled
      view.zoom = bucket * factor
      let labels = Self.revealed(view, settled: settled, answer: "Châtelet", pick: "Les Halles")
      let boxes = Self.boxes(labels, in: view)
      for (i, box) in boxes.enumerated() {
        #expect(!boxes[(i + 1)...].contains { StationMap.overlaps($0, box) }, "zoom \(view.zoom)")
      }
      let dot = Theme.Station.placeSize(Theme.Station.placeDot, zoom: view.zoom)
      let dots = Self.map.stations.map { PlaceMap.markRect(center: view.point($0.x, $0.y), diameter: dot) }
      for place in labels.places {
        guard let box = place.label(in: view) else { continue }
        #expect(!dots.contains { StationMap.overlaps($0, box) }, "\(place.name) at zoom \(view.zoom)")
      }
    }
  }

  static func key(_ view: Viewport, start: Viewport? = nil) -> PlaceMap.LabelCache.Key {
    PlaceMap.LabelCache.Key(
      map: map, viewport: view, start: start, textSize: .large, target: nil, names: [], answer: nil, pick: nil,
      hidden: [], roundels: []
    )
  }

  /// AC 10: the cache key takes the view's zoom step, never its centre.
  @Test func theLabelKeyIgnoresTheCentre() {
    var a = Self.phone
    a.zoom = 4
    a.center = Self.unit("Châtelet")
    var b = a
    b.center = Self.unit("Nation")
    #expect(Self.key(a) == Self.key(b))
    #expect(Self.key(a, start: Self.fourX) == Self.key(b, start: Self.fourX))
    var c = a
    c.zoom = 6
    #expect(Self.key(a) != Self.key(c))
  }

  /// AC 10: a pan and a pinch within the bucket lay the labels out once; the next bucket once more.
  @Test func labelsAreLaidOutOncePerBucket() {
    let cache = PlaceMap.LabelCache()
    func draw(_ view: Viewport) {
      let key = Self.key(view)
      _ = cache.labels(key) {
        PlaceMap.drawnLabels(
          Self.map, layout: key.layout, target: nil, names: [], answer: nil, pick: nil, hidden: [], roundels: [],
          measure: Self.measure
        )
      }
    }
    var view = Self.fourX
    for _ in 0..<40 {
      view = view.panned(by: CGSize(width: 3, height: -2))
      draw(view)
    }
    for _ in 0..<5 {
      view = view.zoomed(by: 1.02, at: CGPoint(x: 201, y: 234))
      draw(view)
    }
    #expect(cache.layouts == 1)
    draw(view.zoomed(by: 1.3, at: CGPoint(x: 201, y: 234)))
    #expect(cache.layouts == 2)
  }
}
