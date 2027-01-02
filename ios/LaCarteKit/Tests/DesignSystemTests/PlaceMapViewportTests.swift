import CoreGraphics
import SwiftUI
import Testing

@testable import APIClient
@testable import DesignSystem

/// Spec 051 AC 22: the place map's viewport on the API's Paris network map, in a 342 × 480 pt frame (`s` = 171). The
/// web's `placeMap.ts` tests the same cases with the same numbers.
struct PlaceMapViewportTests {
  typealias Viewport = PlaceMap.Viewport

  static let map = NetworkMap.parisFixture
  static let size = CGSize(width: 342, height: 480)
  static let fitted = Viewport(size: size)
  /// 16×, anchored on Châtelet's 1× dot (163.647, 207.6126).
  static let zoomed = Viewport(size: size, zoom: 16, center: CGPoint(x: -0.0403125, y: -0.1775625))

  static func station(_ name: String) -> NetworkMapStation {
    map.stations.first { $0.name == name }!
  }

  static func isClose(_ a: Viewport, _ b: Viewport) -> Bool {
    a.size == b.size && abs(a.zoom - b.zoom) < 1e-9 && abs(a.center.x - b.center.x) < 1e-9
      && abs(a.center.y - b.center.y) < 1e-9
  }

  @Test func sizesFollowTheZoomCurve() {
    #expect(Theme.Station.placeSize(Theme.Station.placeDot, zoom: 1) == 3)
    #expect(Theme.Station.placeSize(Theme.Station.placeDot, zoom: 4) == 7.5)
    #expect(Theme.Station.placeSize(Theme.Station.placeDot, zoom: 16) == 12)
    #expect(Theme.Station.placeSize(Theme.Station.placeStroke, zoom: 1) == 2)
    #expect(Theme.Station.placeSize(Theme.Station.placeStroke, zoom: 4) == 3.5)
    #expect(Theme.Station.placeSize(Theme.Station.placeStroke, zoom: 16) == 5)
    // Held at the ends while a pinch rubber-bands past them.
    #expect(Theme.Station.placeSize(Theme.Station.placeDot, zoom: 0.85) == 3)
    #expect(Theme.Station.placeSize(Theme.Station.placeDot, zoom: 18) == 12)
  }

  /// Decision 6: `(midX + x·s, midY + y·s)`, `s = min(width, height) / 2`; every station inside the frame.
  @Test func theFittedViewShowsTheWholeNetwork() {
    #expect(Self.fitted.point(0, 0) == CGPoint(x: 171, y: 240))
    #expect(Self.fitted.point(1, -1) == CGPoint(x: 342, y: 69))
    let chatelet = Self.station("Châtelet")
    let point = Self.fitted.point(chatelet.x, chatelet.y)
    #expect(abs(point.x - 163.647) < 1e-9 && abs(point.y - 207.6126) < 1e-9)
    #expect(abs(Self.fitted.unit(point).x - chatelet.x) < 1e-12)
    let frame = CGRect(origin: .zero, size: Self.size)
    #expect(Self.map.stations.allSatisfy { frame.contains(Self.fitted.point($0.x, $0.y)) })
    // 16× at Châtelet's dot keeps it under the finger.
    let zoomed = Self.fitted.zoomed(by: 16, at: point)
    #expect(Self.isClose(zoomed, Self.zoomed))
  }

  /// The table both clients share: a tap → the station it selects (nil = nothing within 22 pt).
  @Test(arguments: [
    (false, 55.34, 157.42, "La Défense"),
    (false, 76.34, 157.42, "Esplanade de La Défense"),
    (false, 64.44, 250.81, "Marcel Sembat"),
    (false, 49.44, 275.81, nil),
    (false, 163.65, 207.61, "Châtelet"),
    (false, 169.65, 207.61, "Hôtel de Ville"),
    (false, 10, 10, nil),
    (true, 183.65, 207.61, "Châtelet"),
    (true, 148.65, 192.61, "Châtelet"),
    (true, 153.67, 114.59, "Les Halles"),
    (true, 158.66, 161.10, nil),
  ] as [(Bool, Double, Double, String?)])
  func aTapSelectsTheNearestDotWithin22Points(zoomed: Bool, tapX: Double, tapY: Double, expected: String?) {
    let viewport = zoomed ? Self.zoomed : Self.fitted
    let index = viewport.station(at: CGPoint(x: tapX, y: tapY), in: Self.map.stations)
    #expect(index.map { Self.map.stations[$0].name } == expected)
  }

  @Test func zoomingStaysWithinLimits() {
    #expect(Self.fitted.zoomed(by: 100, at: CGPoint(x: 171, y: 240)) == Viewport(size: Self.size, zoom: 16))
    #expect(Self.fitted.zoomed(by: 0.5, at: .zero) == Self.fitted)
    let four = Viewport(size: Self.size, zoom: 4, center: CGPoint(x: 0.1, y: 0.1))
    #expect(
      four.zoomed(by: 0.5, at: CGPoint(x: 171, y: 240))
        == Viewport(size: Self.size, zoom: 2, center: CGPoint(x: 0.1, y: 0.1))
    )
  }

  /// The fitted view's frame always covers the frame: nothing pans at 1×; at 16× the middle reaches 15/16 of the way.
  @Test func panningIsClampedToTheFittedFrame() {
    #expect(Self.fitted.panned(by: CGSize(width: 100, height: -50)) == Self.fitted)
    let far = Viewport(size: Self.size, zoom: 16, center: CGPoint(x: 2, y: -2)).clamped()
    #expect(far == Viewport(size: Self.size, zoom: 16, center: CGPoint(x: 0.9375, y: -240.0 / 171 * 0.9375)))
    let two = Viewport(size: Self.size, zoom: 2)
    // The map follows the finger: dragging right shows what lies left.
    #expect(abs(two.panned(by: CGSize(width: 34.2, height: 0)).center.x + 0.1) < 1e-12)
  }

  /// Decision 7 (amended): centred on the answer and the pick at the zoom that fits both 44 pt inside, within 1…16;
  /// the answer alone keeps the zoom.
  @Test func theRevealFramesTheAnswerAndThePick() {
    let chatelet = Self.station("Châtelet")
    let six = Viewport(size: Self.size, zoom: 6)
    #expect(six.framing(answer: chatelet, pick: nil) == Viewport(size: Self.size, zoom: 6, center: CGPoint(x: -0.043, y: -0.1894)))

    let near = Self.fitted.framing(answer: chatelet, pick: Self.station("Les Halles"))
    #expect(Self.isClose(near, Viewport(size: Self.size, zoom: 16, center: CGPoint(x: -0.04665, y: -0.2064))))

    let laDefense = Self.station("La Défense")
    let far = Viewport(size: Self.size, zoom: 16).framing(answer: laDefense, pick: Self.station("Château de Vincennes"))
    #expect(Self.isClose(far, Viewport(size: Self.size, zoom: 1.268471491852318, center: CGPoint(x: -0.0909, y: -0.2742))))
    let inner = CGRect(origin: .zero, size: Self.size).insetBy(dx: 43.999, dy: 43.999)
    #expect(inner.contains(far.point(laDefense.x, laDefense.y)))
  }

  @Test func theResultLineSaysHowFarAWrongPickIs() {
    #expect(PlaceMap.result(Self.map, answer: "Châtelet", pick: "Châtelet") == "Right")
    #expect(PlaceMap.result(Self.map, answer: "Châtelet", pick: "Les Halles") == "You picked Les Halles · 0.4 km away")
    #expect(PlaceMap.result(Self.map, answer: "Châtelet", pick: "La Défense") == "You picked La Défense · 8.9 km away")
    #expect(PlaceMap.result(Self.map, answer: "Châtelet", pick: nil) == nil)
  }

  @Test func aZeroFrameClampsWithoutNaN() {
    let clamped = Viewport(size: .zero, zoom: 4, center: CGPoint(x: 0.5, y: 0.5)).clamped()
    #expect(clamped == Viewport(size: .zero, zoom: 4, center: CGPoint(x: 0.5, y: 0.5)))
  }

  // The label rule: the web's `placeMap.test.ts` cases, same numbers.

  static func rect(_ x: CGFloat, _ y: CGFloat, _ size: CGSize) -> CGRect {
    CGRect(origin: CGPoint(x: x, y: y), size: size)
  }

  @Test func theAnswersNameGoesRightThePicksAwayFromIt() {
    let size = CGSize(width: 60, height: 14)
    let answer = PlaceMap.LabelMark(center: CGPoint(x: 100, y: 200), diameter: 26, size: size)
    let pick = PlaceMap.LabelMark(center: CGPoint(x: 140, y: 160), diameter: 22, size: size)
    let labels = PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: pick)
    #expect(labels.answer == Self.rect(117, 193, size))
    // The answer's name is on the right: the pick's goes left (15 pt from its centre), clear of it and of the target.
    #expect(labels.pick == Self.rect(65, 153, size))
    // A pick level with the answer, 40 pt right: the answer's name would cover its mark, so it goes left; the pick's
    // then goes right, away from it.
    var level = pick
    level.center = CGPoint(x: 140, y: 195)
    let both = PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: level)
    #expect(both.answer == Self.rect(23, 193, size) && both.pick == Self.rect(155, 188, size))
    // Near the right edge the answer's name goes left.
    var edge = answer
    edge.center = CGPoint(x: 330, y: 200)
    #expect(PlaceMap.revealLabels(frame: Self.size, answer: edge, pick: nil).answer == Self.rect(253, 193, size))
    // The answer's name keeps 4 pt from the pick's mark: a pick just right of it sends the name left.
    var right = pick
    right.center = CGPoint(x: 150, y: 200)
    #expect(PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: right).answer == Self.rect(23, 193, size))
  }

  @Test func aNameTakesTheFirstSideClearOfTracksAndLandmarksElseOfTheMarks() {
    let size = CGSize(width: 60, height: 14)
    let answer = PlaceMap.LabelMark(center: CGPoint(x: 100, y: 200), diameter: 26, size: size)
    func segment(_ a: CGPoint, _ b: CGPoint) -> PlaceMap.TrackSegment { PlaceMap.TrackSegment(a: a, b: b, halfWidth: 2) }
    // A horizontal track through the answer (2 pt half width): right and left are on it, above is clear.
    let track = [segment(CGPoint(x: 0, y: 200), CGPoint(x: 342, y: 200))]
    #expect(PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: nil, tracks: track).answer == Self.rect(70, 169, size))
    // The track 4 pt below the label's box (half width 2 + nothing between): still clear on the right.
    let below = [segment(CGPoint(x: 0, y: 211), CGPoint(x: 342, y: 211))]
    #expect(PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: nil, tracks: below).answer.minX == 117)
    // A landmark 3 pt right of the right-side box: too close (4 pt), so left.
    let landmark = CGRect(x: 180, y: 190, width: 50, height: 12)
    #expect(
      PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: nil, landmarks: [landmark]).answer == Self.rect(23, 193, size)
    )
    // A cross through the mark: every straight side is on a track, the first diagonal (upper-right) is clear.
    let cross = track + [segment(CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 480))]
    #expect(
      PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: nil, tracks: cross).answer == Self.rect(117, 169, size)
    )
  }

  @Test func whenNoSideClearsTheTracksTheNameTakesTheLeastTrackUnderIt() {
    let size = CGSize(width: 60, height: 14)
    let answer = PlaceMap.LabelMark(center: CGPoint(x: 100, y: 200), diameter: 26, size: size)
    func segment(_ a: CGPoint, _ b: CGPoint) -> PlaceMap.TrackSegment { PlaceMap.TrackSegment(a: a, b: b, halfWidth: 0) }
    // Two horizontal tracks cover every side (y 176 the upper row, 200 the middle, 224 the lower), and a vertical one
    // the middle column; short stubs add more under the right (10 pt) and the left (6 pt). Every side's base: the
    // horizontal track through its box. Straight sides: right 60 + 10, left 60 + 6, above 60 + 14, below 60 + 14;
    // diagonals 60 each: the first of them in order, upper-right, wins the tie.
    let tracks = [
      segment(CGPoint(x: 0, y: 176), CGPoint(x: 342, y: 176)),
      segment(CGPoint(x: 0, y: 200), CGPoint(x: 342, y: 200)),
      segment(CGPoint(x: 0, y: 224), CGPoint(x: 342, y: 224)),
      segment(CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 480)),
      segment(CGPoint(x: 150, y: 195), CGPoint(x: 150, y: 205)),
      segment(CGPoint(x: 50, y: 195), CGPoint(x: 50, y: 201)),
    ]
    #expect(
      PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: nil, tracks: tracks).answer == Self.rect(117, 169, size)
    )
    // 10 pt more under the upper-right: the least is now the upper-left's 60, first in order of the remaining ties.
    let busier = tracks + [segment(CGPoint(x: 160, y: 170), CGPoint(x: 160, y: 180))]
    #expect(
      PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: nil, tracks: busier).answer == Self.rect(23, 169, size)
    )
  }

  @Test func theLengthUnderABoxIsTheClippedSegment() {
    let box = CGRect(x: 10, y: 10, width: 20, height: 10)
    #expect(PlaceMap.lengthInRect(CGPoint(x: 0, y: 15), CGPoint(x: 40, y: 15), box) == 20)
    #expect(abs(PlaceMap.lengthInRect(CGPoint(x: 15, y: 0), CGPoint(x: 15, y: 12), box) - 2) < 1e-9)
    #expect(PlaceMap.lengthInRect(CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10), box) == 0)
    #expect(PlaceMap.lengthInRect(CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 0), box) == 0)
  }

  @Test func aSegmentIsClippedAgainstABoxTouchingCounts() {
    let box = CGRect(x: 10, y: 10, width: 20, height: 10)
    func hits(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat) -> Bool {
      PlaceMap.segmentHitsRect(CGPoint(x: ax, y: ay), CGPoint(x: bx, y: by), box)
    }
    #expect(hits(0, 15, 40, 15))
    #expect(!hits(0, 0, 40, 0))
    #expect(!hits(0, 0, 9, 9))
    #expect(hits(0, 0, 10, 10))
    #expect(hits(15, 12, 16, 13))
    #expect(hits(0, 40, 40, 0))
  }

  /// 3×, centred: `tiny` places stations and landmarks at frame points in this view.
  static let three = Viewport(size: size, zoom: 3)

  /// The Paris map with only these landmarks and stations (given in frame points at `three`), no edges.
  static func tiny(_ places: KeyValuePairs<String, CGPoint>, stations: [CGPoint] = []) -> NetworkMap {
    var m = map
    m.stations = stations.enumerated().map { i, p in
      let u = three.unit(p)
      return NetworkMapStation(name: "S\(i)", x: u.x, y: u.y)
    }
    m.edges = []
    m.base.places = places.map { name, p in
      let u = three.unit(p)
      return TransitMap.Place(name: name, x: u.x, y: u.y)
    }
    return m
  }

  static func names(
    _ map: NetworkMap, hidden: [String] = [], viewport: Viewport = three, marks: [CGRect] = []
  ) -> [String] {
    PlaceMap.visiblePlaces(map, hidden: hidden, viewport: viewport, measure: measure, marks: marks).map(\.name)
  }

  static func measure(_: String) -> CGSize { CGSize(width: 80, height: 12) }

  @Test func landmarksShowFrom3TimesMinusTheCardsHiddenOnes() {
    let m = Self.tiny(["A": CGPoint(x: 100, y: 100), "B": CGPoint(x: 100, y: 200)])
    var below = Self.three
    below.zoom = 2.9
    #expect(Self.names(m, viewport: below) == [])
    #expect(Self.names(m) == ["A", "B"])
    #expect(Self.names(m, hidden: ["A"]) == ["B"])
  }

  /// Spec 065 decision 2 (AC 3): no frame test; a landmark across the frame's edge, or wholly outside it, is kept and
  /// left to the frame's clip and fade.
  @Test func aLandmarkAcrossTheFrameEdgeIsKept() {
    let edge = Self.tiny([
      "Left": CGPoint(x: 10, y: 100), "Top": CGPoint(x: 200, y: 2), "Right": CGPoint(x: 340, y: 300),
      "Out": CGPoint(x: 200, y: 600),
    ])
    #expect(Self.names(edge) == ["Left", "Top", "Right", "Out"])
  }

  static func landmarks(
    _ map: NetworkMap, viewport: Viewport = three, ring: CGRect? = nil, marks: [CGRect] = []
  ) -> [PlaceMap.Landmark] {
    PlaceMap.visiblePlaces(map, hidden: [], viewport: viewport, measure: measure, ring: ring, marks: marks)
  }

  /// `labelRect` of a landmark's 16 pt marker at the origin, on `side`, for `measure`'s 80 × 12 name.
  static func side(_ side: PlaceMap.LabelSide) -> CGRect {
    PlaceMap.labelOffset(diameter: Theme.Station.placeLandmark, size: measure(""), side)
  }

  /// Spec 066 AC 3, 5: a marker's badge (its box and 1.5 pt halo) keeps 3 pt from a station dot; the marker yields to
  /// a mark, the asked ring grown by 16 more, or an earlier landmark (each 4 pt clear); a badge 2.5 pt from a dot draws
  /// nothing, though its name has room; a track under the marker, outside every gap, drops nothing.
  @Test func aMarkerYieldsToDotsMarksTheRingAndEarlierLandmarks() throws {
    let point = CGPoint(x: 100, y: 100)  // marker 92…108, badge 90.5…109.5
    let r = Theme.Station.placeSize(Theme.Station.placeDot, zoom: 3) / 2
    #expect(Self.landmarks(Self.tiny(["A": point], stations: [CGPoint(x: 100, y: 109.5 + 2.5 + r)])).isEmpty)
    var clear = Self.tiny(["A": point], stations: [CGPoint(x: 100, y: 109.5 + 3.5 + r), CGPoint(x: 100, y: -300)])
    clear.edges = [.init(a: 0, b: 1, lines: ["1"])]
    let drawn = Self.landmarks(clear)
    #expect(drawn.map(\.name) == ["A"] && drawn.map(\.labelOffset) == [Self.side(.right)])
    #expect(try #require(drawn.first).marker(in: Self.three) == PlaceMap.markRect(center: point, diameter: 16))
    func mark(_ x: CGFloat) -> [CGRect] { [PlaceMap.markRect(center: CGPoint(x: x, y: 100), diameter: 22)] }
    #expect(Self.names(Self.tiny(["A": point]), marks: mark(108 + 11 + 3.99)) == [])
    #expect(Self.names(Self.tiny(["A": point]), marks: mark(108 + 11 + 4.01)) == ["A"])
    func ring(_ x: CGFloat) -> CGRect { PlaceMap.markRect(center: CGPoint(x: x, y: 100), diameter: 26) }
    #expect(Self.landmarks(Self.tiny(["A": point]), ring: ring(108 + 4 + 16 + 13 - 0.01)).isEmpty)
    #expect(Self.landmarks(Self.tiny(["A": point]), ring: ring(108 + 4 + 16 + 13 + 0.01)).map(\.name) == ["A"])
    // Two landmarks: the later is dropped within 4 pt of the earlier's marker (server order wins).
    #expect(Self.names(Self.tiny(["A": point, "B": CGPoint(x: 100, y: 119.99)])) == ["A"])
    #expect(Self.names(Self.tiny(["A": point, "B": CGPoint(x: 100, y: 120.01)])) == ["A", "B"])
  }

  /// Spec 066 AC 2: the marker is 16 pt at every zoom, centred on its point.
  @Test(arguments: [3.36, 6, 16])
  func aMarkerIs16PointsAtEveryZoom(_ zoom: Double) {
    let viewport = Viewport(size: Self.size, zoom: zoom)
    let landmark = PlaceMap.Landmark(name: "A", anchor: CGPoint(x: 0.1, y: -0.2), labelOffset: Self.side(.right))
    let box = landmark.marker(in: viewport)
    #expect(box.size == CGSize(width: 16, height: 16))
    #expect(CGPoint(x: box.midX, y: box.midY) == viewport.point(0.1, -0.2))
  }

  /// Spec 066 decision 1.3: a name takes the first valid side, right first; a dot in the way (grown by
  /// `placeDotClearance`) makes a side invalid.
  @Test func aNameTakesTheFirstSideClearOfTheDots() {
    let point = CGPoint(x: 100, y: 100)  // right name 112…192 × 94…106
    #expect(Self.landmarks(Self.tiny(["A": point])).map(\.labelOffset) == [Self.side(.right)])
    let r = Theme.Station.placeSize(Theme.Station.placeDot, zoom: 3) / 2 + Theme.Station.placeDotClearance
    let near = Self.tiny(["A": point], stations: [CGPoint(x: 150, y: 106 + r - 0.01)])
    #expect(Self.landmarks(near).map(\.labelOffset) == [Self.side(.left)])
    let clear = Self.tiny(["A": point], stations: [CGPoint(x: 150, y: 106 + r + 0.01)])
    #expect(Self.landmarks(clear).map(\.labelOffset) == [Self.side(.right)])
  }

  /// Spec 066 AC 6: landmarks are placed whole in server order: the first's name takes its right, over the second's
  /// marker, so the second is dropped, marker and name.
  @Test func anEarlierLandmarksNameDropsALaterLandmark() {
    let m = Self.tiny(["A": CGPoint(x: 100, y: 100), "B": CGPoint(x: 150, y: 100)])
    let landmarks = Self.landmarks(m)
    #expect(landmarks.map(\.name) == ["A"] && landmarks.map(\.labelOffset) == [Self.side(.right)])
  }

  /// Marks 5 pt off a marker at (100, 100) (its box 92…108) on its four sides, covering every side its name could take.
  static let boxedIn = [
    CGRect(x: 0, y: 60, width: 87, height: 80), CGRect(x: 113, y: 60, width: 100, height: 80),
    CGRect(x: 87, y: 60, width: 26, height: 27), CGRect(x: 87, y: 113, width: 26, height: 27),
  ]

  /// Spec 066 AC 6, 8: a landmark with no valid side is not drawn, and the next is placed as if it weren't there.
  @Test func aLandmarkWithNoRoomForItsNameIsNotDrawnAndBlocksNothing() {
    let b = CGPoint(x: 100, y: 160)  // its marker 152…168, its name on the right 112…192 × 154…166
    let alone = Self.landmarks(Self.tiny(["B": b]), marks: Self.boxedIn)
    let after = Self.landmarks(Self.tiny(["A": CGPoint(x: 100, y: 100), "B": b]), marks: Self.boxedIn)
    #expect(Self.landmarks(Self.tiny(["A": CGPoint(x: 100, y: 100)]), marks: Self.boxedIn).isEmpty)
    #expect(after.map(\.name) == ["B"] && after == alone)
  }

  /// Spec 066 AC 7: a track through the right side, beyond its gap: the name takes the left, valid and clear of it,
  /// over the earlier, valid but crossed right.
  @Test func aNameTakesTheFirstSideOffTheTracks() {
    var m = Self.tiny(["A": CGPoint(x: 100, y: 100)], stations: [CGPoint(x: 150, y: 0), CGPoint(x: 150, y: 300)])
    m.edges = [.init(a: 0, b: 1, lines: ["1"])]
    #expect(Self.landmarks(m).map(\.labelOffset) == [Self.side(.left)])
  }

  /// A 80 × 12 name and the marks around a marker at (100, 100) that leave its name only the side below
  /// (60…140 × 112…124; its gap 60…140 × 108…112).
  static func belowOnly(dots: [CGRect] = [], tracks: [PlaceMap.TrackSegment] = []) -> [(index: Int, label: CGRect)] {
    let marks = [
      CGRect(x: 0, y: 60, width: 200, height: 20), CGRect(x: 149, y: 99, width: 2, height: 2),
      CGRect(x: 39, y: 99, width: 2, height: 2), CGRect(x: 169, y: 117, width: 2, height: 2),
      CGRect(x: 29, y: 117, width: 2, height: 2),
    ]
    return PlaceMap.placeLandmarks(
      [("A", CGPoint(x: 100, y: 100))], measure: measure, ring: nil, marks: marks, dots: dots, tracks: tracks
    )
  }

  /// A 80 × 12 name and the marks around a marker at (100, 100) that leave its name only the upper left
  /// (8…88 × 76…88; its gap 8…108 × 88…92).
  static func upperLeftOnly(tracks: [PlaceMap.TrackSegment] = []) -> [(index: Int, label: CGRect)] {
    let marks = [
      CGRect(x: 0, y: 120, width: 200, height: 20), CGRect(x: 149, y: 99, width: 2, height: 2),
      CGRect(x: 39, y: 99, width: 2, height: 2), CGRect(x: 99, y: 79, width: 2, height: 2),
      CGRect(x: 149, y: 79, width: 2, height: 2),
    ]
    return PlaceMap.placeLandmarks(
      [("A", CGPoint(x: 100, y: 100))], measure: measure, ring: nil, marks: marks, dots: [], tracks: tracks
    )
  }

  /// Spec 066 AC 7a (decision 6): a side whose gap, the strip between name and marker, a track or a dot crosses is not
  /// taken.
  @Test func aSideWithATrackOrADotBetweenNameAndMarkerIsNotTaken() {
    func segment(_ a: CGPoint, _ b: CGPoint) -> PlaceMap.TrackSegment { .init(a: a, b: b, halfWidth: 1.5) }
    let marker = PlaceMap.markRect(center: CGPoint(x: 100, y: 100), diameter: 16)
    // A vertical track through the 4 pt strip between the marker and its right name: the name goes left.
    let right = PlaceMap.placeLandmarks(
      [("A", CGPoint(x: 100, y: 100))], measure: Self.measure, ring: nil, marks: [], dots: [],
      tracks: [segment(CGPoint(x: 110, y: 0), CGPoint(x: 110, y: 300))]
    )
    #expect(right.map(\.label) == [Self.side(.left).offsetBy(dx: 100, dy: 100)])
    // Below, wider than the marker: a track or a dot across the name's top edge 10 pt left of the marker's box.
    #expect(Self.belowOnly().map(\.label) == [Self.side(.below).offsetBy(dx: 100, dy: 100)])
    #expect(Self.belowOnly(tracks: [segment(CGPoint(x: 82, y: 100), CGPoint(x: 82, y: 118))]).isEmpty)
    #expect(Self.belowOnly(dots: [CGRect(x: 81, y: 108, width: 2, height: 2)]).isEmpty)
    // A track through the name's lower half, clear of its top edge: below stays valid (the least track under it).
    let lower = Self.belowOnly(tracks: [segment(CGPoint(x: 0, y: 121), CGPoint(x: 200, y: 121))])
    #expect(lower.map(\.label) == [Self.side(.below).offsetBy(dx: 100, dy: 100)])
    // Orsay: a track down through an upper-left name's bottom edge, between name and badge.
    let upperLeft = Self.side(.upperLeft).offsetBy(dx: 100, dy: 100)
    #expect(PlaceMap.landmarkGap(marker, upperLeft, .upperLeft) == CGRect(x: 8, y: 88, width: 100, height: 4))
    #expect(Self.upperLeftOnly().map(\.label) == [upperLeft])
    #expect(Self.upperLeftOnly(tracks: [segment(CGPoint(x: 90, y: 70), CGPoint(x: 90, y: 100))]).isEmpty)
    // On the right and left, the gap spans the marker's height only, however tall the name.
    let tall = PlaceMap.labelRect(
      .init(center: CGPoint(x: 100, y: 100), diameter: 16, size: CGSize(width: 80, height: 24)), .right
    )
    #expect(PlaceMap.landmarkGap(marker, tall, .right) == CGRect(x: 108, y: 92, width: 4, height: 16))
    // Every side's gap crossed (a square of track 2 pt round the marker): neither marker nor name.
    let corners = [CGPoint(x: 90, y: 90), CGPoint(x: 110, y: 90), CGPoint(x: 110, y: 110), CGPoint(x: 90, y: 110)]
    let boxed = PlaceMap.placeLandmarks(
      [("A", CGPoint(x: 100, y: 100))], measure: Self.measure, ring: nil, marks: [], dots: [],
      tracks: zip(corners, corners.dropFirst() + [corners[0]]).map { segment($0, $1) }
    )
    #expect(boxed.isEmpty)
  }

  /// Spec 066 decision 1.3: with an asked ring, the sides facing away from it come first.
  @Test func aNameFacesAwayFromTheAskedRing() {
    let ring = PlaceMap.markRect(center: CGPoint(x: 200, y: 100), diameter: 26)
    let landmarks = Self.landmarks(Self.tiny(["A": CGPoint(x: 100, y: 100)]), ring: ring)
    #expect(landmarks.map(\.labelOffset) == [Self.side(.left)])
  }

  /// Decision 1.4: a revealed name keeps clear of a landmark it can: a marker where the answer's right-side name would
  /// go sends the name left, and the landmark stays.
  @Test func aRevealedNameAvoidsTheLandmarksItCan() throws {
    let size = CGSize(width: 60, height: 14)
    let answer = PlaceMap.LabelMark(center: CGPoint(x: 200, y: 200), diameter: 26, size: size)
    let labels = PlaceMap.placeLabels(
      Self.tiny(["R": CGPoint(x: 260, y: 200)]), hidden: [], viewport: Self.three, measure: Self.measure,
      answer: answer, pick: nil
    )
    let sides = try #require(labels.sides)
    #expect(PlaceMap.labelRect(answer, sides.answer) == Self.rect(123, 193, size))
    #expect(labels.places.map(\.name) == ["R"] && labels.places[0].labelOffset == Self.side(.right))
  }

  /// Spec 066 AC 8, decision 1.4: a revealed name over a landmark's name or over its marker drops the landmark whole.
  @Test func aRevealedNameDropsTheLandmarkUnderIt() {
    let viewport = Self.three
    let a = PlaceMap.Landmark(name: "A", anchor: viewport.unit(CGPoint(x: 100, y: 100)), labelOffset: Self.side(.right))
    let b = PlaceMap.Landmark(name: "B", anchor: viewport.unit(CGPoint(x: 100, y: 200)), labelOffset: Self.side(.right))
    let overName = CGRect(x: 150, y: 90, width: 60, height: 14)
    let overMarker = CGRect(x: 80, y: 180, width: 20, height: 14)
    #expect(PlaceMap.clearing([a, b], of: [overName], in: viewport) == [b])
    #expect(PlaceMap.clearing([a, b], of: [overMarker], in: viewport) == [a])
    #expect(PlaceMap.clearing([a, b], of: [], in: viewport) == [a, b])
  }

  /// A place card's frame at 3×: `size` with its 40 pt fades on every side.
  static let faded = Viewport(size: size, insets: Theme.Station.mapCardFades, zoom: 3)

  /// A landmark drawn in `viewport` with its marker centred on `point` and its 80 × 12 name on `side`.
  static func landmark(_ point: CGPoint, _ side: PlaceMap.LabelSide, in viewport: Viewport = faded) -> PlaceMap.Landmark {
    PlaceMap.Landmark(name: "A", anchor: viewport.unit(point), labelOffset: Self.side(side))
  }

  /// Spec 066 AC 14 (decision 8): marker and name share the lowest fade over both boxes. A name 10 pt into a 40 pt fade
  /// (30 pt from the edge), its marker in the clear area: both at the name's opacity, the place card's linear fade
  /// from its 1 pt lip (29 / 39) or the station card's feather (25 % at 20 pt, so 0.625), on each of the four sides.
  @Test(arguments: [
    (CGPoint(x: 171, y: 54), PlaceMap.LabelSide.above),  // name 30…42 from the top
    (CGPoint(x: 171, y: 426), .below),  // name 438…450, 30 pt from the bottom
    (CGPoint(x: 122, y: 240), .left),  // name 30…110 from the left
    (CGPoint(x: 220, y: 240), .right),  // name 232…312, 30 pt from the right
  ])
  func aLandmarkFadesAsOneUnit(_ point: CGPoint, _ side: PlaceMap.LabelSide) {
    let place = Self.landmark(point, side)
    #expect(Self.faded.clear.contains(place.marker(in: Self.faded)))
    #expect(abs(place.opacity(in: Self.faded, fade: .card(Theme.Station.mapCardFades)) - 29 / 39) < 1e-9)
    #expect(abs(place.opacity(in: Self.faded, fade: .feather) - 0.625) < 1e-9)
  }

  /// Spec 066 AC 14: 1 wholly in the clear area or on a map without fades; 0 touching the frame's edge; a pan changes
  /// the opacity, never the marker's or name's place on the map.
  @Test func aLandmarksOpacityFollowsTheFadesOnly() {
    let fade = EdgeFade.card(Theme.Station.mapCardFades)
    #expect(Self.landmark(CGPoint(x: 171, y: 240), .right).opacity(in: Self.faded, fade: fade) == 1)
    let top = Self.landmark(CGPoint(x: 171, y: 24), .above)  // name 0…12
    #expect(top.opacity(in: Self.faded, fade: fade) == 0)
    #expect(top.opacity(in: Self.faded, fade: .feather) == 0)
    #expect(top.opacity(in: Self.faded, fade: nil) == 1)
    let place = Self.landmark(CGPoint(x: 171, y: 74), .above)  // name 50…62, clear
    let panned = Self.faded.panned(by: CGSize(width: 0, height: -20))  // name 30…42
    #expect(place.opacity(in: Self.faded, fade: fade) == 1)
    #expect(abs(place.opacity(in: panned, fade: fade) - 29 / 39) < 1e-9)
    for (before, after) in zip(place.boxes(in: Self.faded), place.boxes(in: panned)) {
      #expect(abs(after.minX - before.minX) < 1e-9 && abs(after.minY - before.minY + 20) < 1e-9)
      #expect(after.size == before.size)
    }
  }

  /// Spec 066 AC 5 on the Paris fixture at 3.36×, 6× and 16×: every kept badge keeps 3 pt from every dot, every name
  /// clears every dot (grown by `placeDotClearance`), and every name clears every other marker and name (grown by `placeLabelClearance`).
  @Test(arguments: [3.36, 6, 16])
  func landmarkNamesClearDotsMarkersAndEachOther(_ zoom: Double) {
    let viewport = Viewport(size: CGSize(width: 390, height: 340), insets: Theme.Station.mapCardFades, zoom: zoom)
    let measure = StationMap.Layout.Measure.system(.large)
    let kept = PlaceMap.visiblePlaces(Self.map, hidden: [], viewport: viewport, measure: measure.place)
    let dot = Theme.Station.placeSize(Theme.Station.placeDot, zoom: zoom)
    let dots = Self.map.stations.map { PlaceMap.markRect(center: viewport.point($0.x, $0.y), diameter: dot) }
    let c = Theme.Station.placeLabelClearance
    #expect(!kept.isEmpty)
    for (i, place) in kept.enumerated() {
      let label = place.label(in: viewport)
      let clear = label.insetBy(dx: -Theme.Station.placeDotClearance, dy: -Theme.Station.placeDotClearance)
      #expect(!dots.contains { StationMap.overlaps($0, clear) }, "\(place.name) on a dot at \(zoom)×")
      let room = Theme.Station.placeLandmarkHalo + Theme.Station.placeLandmarkDotMargin
      let badge = place.marker(in: viewport).insetBy(dx: -room, dy: -room)
      #expect(!dots.contains { StationMap.overlaps($0, badge) }, "\(place.name)'s badge within 3 pt of a dot at \(zoom)×")
      let grown = label.insetBy(dx: -c, dy: -c)
      let others = kept.indices.filter { $0 != i }.flatMap { kept[$0].boxes(in: viewport) }
      #expect(!others.contains { StationMap.overlaps($0, grown) }, "\(place.name) on a landmark at \(zoom)×")
    }
  }

  /// Spec 066 AC 5: on a station map card, landmarks keep the asked ring's 16 pt margin and clear its offered names.
  @MainActor @Test(arguments: [Card].stationMapFixtures.indices)
  func aStationMapCardsLandmarksKeepOffTheRingAndNames(_ index: Int) throws {
    let card = try #require([Card].stationMapFixtures[index].transit?.map)
    guard card.ask == .station, let target = Self.map.stations.firstIndex(where: { $0.name == card.stations[0].name })
    else { return }
    let start = StationMapZoomTests.start(card, CGSize(width: 402, height: 340))
    let layout = start.labelLayout(start: start)
    let labels = PlaceMap.drawnLabels(
      Self.map, layout: layout, target: target,
      names: card.stations.dropFirst().compactMap(\.name).compactMap { name in Self.map.stations.firstIndex { $0.name == name } },
      answer: nil, pick: nil, hidden: card.zoom?.hiddenPlaces ?? [], roundels: [], measure: .system(.large)
    )
    let s = Self.map.stations[target]
    let margin = Theme.Station.mapTarget / 2 + Theme.Station.placeLandmarkRingMargin + Theme.Station.placeLabelClearance
    let ring = PlaceMap.markRect(center: layout.point(s.x, s.y), diameter: 2 * margin)
    let names = labels.names.map { $0.box(in: layout) }
    let c = Theme.Station.placeLabelClearance
    for box in labels.places.flatMap({ $0.boxes(in: layout) }) {
      #expect(!StationMap.overlaps(box, ring), "a landmark by the ring")
      #expect(!names.contains { StationMap.overlaps($0, box.insetBy(dx: -c, dy: -c)) }, "a landmark on a name")
    }
  }

  /// Châtelet's revealed name, answered at 16× (centred on it) in a frame, and its view's tracks.
  static func chateletName(
    _ frame: CGSize
  ) -> (answer: PlaceMap.LabelMark, name: CGRect?, tracks: [PlaceMap.TrackSegment]) {
    let chatelet = station("Châtelet")
    let viewport = Viewport(size: frame, zoom: 16).framing(answer: chatelet, pick: nil)
    let measure = StationMap.Layout.Measure.system(.large)
    let answer = PlaceMap.LabelMark(
      center: viewport.point(chatelet.x, chatelet.y), diameter: Theme.Station.mapTarget, size: measure.label("Châtelet")
    )
    let labels = PlaceMap.placeLabels(
      map, hidden: [], viewport: viewport, measure: measure.place, answer: answer,
      pick: nil
    )
    return (answer, labels.sides.map { PlaceMap.labelRect(answer, $0.answer) }, PlaceMap.trackSegments(map, viewport))
  }

  /// The length of track (each segment within the box grown by its half casing) under a box.
  static func trackUnder(_ box: CGRect, _ tracks: [PlaceMap.TrackSegment]) -> CGFloat {
    tracks.reduce(0) { $0 + PlaceMap.lengthInRect($1.a, $1.b, box.insetBy(dx: -$1.halfWidth, dy: -$1.halfWidth)) }
  }

  /// In the phone frame (342×480) every straight side crosses a track: the name goes upper-right, on none.
  @Test func atAHubInThePhoneFrameTheAnswersNameTakesTheUpperRightClearOfTheTracks() {
    let (answer, name, tracks) = Self.chateletName(CGSize(width: 342, height: 480))
    #expect([.right, .left, .above, .below].allSatisfy { Self.trackUnder(PlaceMap.labelRect(answer, $0), tracks) > 0 })
    #expect(name == PlaceMap.labelRect(answer, .upperRight))
    let touches = name.map { box in
      tracks.contains { PlaceMap.segmentHitsRect($0.a, $0.b, box.insetBy(dx: -$0.halfWidth, dy: -$0.halfWidth)) }
    }
    #expect(touches == false)
  }

  /// In a desktop-like frame (590×277, less space per unit at 16×) every side crosses a track: the name takes the side
  /// with the least track under it, lower-left (≈ 11.8 pt, the upper-right ≈ 14.1 pt).
  @Test func atAHubInADesktopFrameTheAnswersNameTakesTheLeastTrack() {
    let (answer, name, tracks) = Self.chateletName(CGSize(width: 590, height: 277))
    let under = PlaceMap.LabelSide.allCases.map { Self.trackUnder(PlaceMap.labelRect(answer, $0), tracks) }
    #expect(under.allSatisfy { $0 > 0 })
    #expect(name == PlaceMap.labelRect(answer, .lowerLeft))
    #expect(name.map { Self.trackUnder($0, tracks) } == under.min())
  }

  /// On the real tracks at 16× (Châtelet, picked Les Halles): Châtelet's name upper-right, Les Halles' to the right.
  @Test func onTheRealTracksThePicksNameTakesItsFirstClearSide() {
    let viewport = Self.fitted.framing(answer: Self.station("Châtelet"), pick: Self.station("Les Halles"))
    let tracks = PlaceMap.trackSegments(Self.map, viewport)
    let size = CGSize(width: 60, height: 14)
    func mark(_ name: String, _ diameter: CGFloat) -> PlaceMap.LabelMark {
      let s = Self.station(name)
      return PlaceMap.LabelMark(center: viewport.point(s.x, s.y), diameter: diameter, size: size)
    }
    let answer = mark("Châtelet", 26)
    let pick = mark("Les Halles", 22)
    let labels = PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: pick, tracks: tracks)
    func onTrack(_ box: CGRect) -> Bool {
      tracks.contains { PlaceMap.segmentHitsRect($0.a, $0.b, box.insetBy(dx: -$0.halfWidth, dy: -$0.halfWidth)) }
    }
    // Châtelet is a five-line hub: every straight side crosses a track, the upper-right is clear.
    #expect(labels.answer == PlaceMap.labelRect(answer, .upperRight))
    #expect(!onTrack(labels.answer))
    // Les Halles: lower-left (away from the answer's name) and the straight sides before right cross a track.
    #expect(onTrack(PlaceMap.labelRect(pick, .lowerLeft)))
    #expect(labels.pick == PlaceMap.labelRect(pick, .right))
    #expect(labels.pick.map(onTrack) == false)
  }

  /// An iPhone 17 Pro's place map slot (spec 061 N12): 402 × 468 pt with its fades.
  static let phone = Viewport(size: CGSize(width: 402, height: 468), insets: Theme.Station.mapCardFades)

  /// Spec 061 N13, AC 16: a place card starts on the stations' central box (5th–95th percentile of x and of y), at the
  /// largest zoom that fits it in the clear area less `mapFeather / 2` each side: 1.937 on Paris on an iPhone 17 Pro,
  /// width-bound, as the web's. The start takes the network alone, so every card of it starts the same, whatever its
  /// station.
  @Test func aPlaceCardStartsFramedOnTheNetworksCentralBox() {
    let stations = Self.map.stations
    let start = Viewport.placeStart(size: Self.phone.size, insets: Self.phone.insets, stations: stations)
    func band(_ values: [Double]) -> (Double, Double) {
      let sorted = values.sorted()
      return (sorted[Int((Double(sorted.count - 1) * 0.05).rounded())], sorted[Int((Double(sorted.count - 1) * 0.95).rounded())])
    }
    let (x, y) = (band(stations.map(\.x)), band(stations.map(\.y)))
    let clear = Self.phone.clear, s = Self.phone.fittedScale, margin = Theme.Station.mapFeather
    let fit = min((clear.width - margin) / ((x.1 - x.0) * s), (clear.height - margin) / ((y.1 - y.0) * s))
    #expect(abs(start.zoom / fit - 1) < 0.02)
    #expect(abs(start.zoom / 1.937 - 1) < 0.02, "the web's placeMap.ts start on the same frame")
    #expect(start.clamped() == start)
    // The box's left and right edges land `mapFeather / 2` inside the clear area; its middle at the clear area's.
    #expect(abs(start.point(x.0, 0).x - (clear.minX + margin / 2)) < 1)
    #expect(abs(start.point(x.1, 0).x - (clear.maxX - margin / 2)) < 1)
    #expect(abs(start.point(0, (y.0 + y.1) / 2).y - clear.midY) < 1)
    // Pinching out reaches 1×, where every station is in the frame.
    var out = start
    out.zoom = 0.5
    out = out.clamped()
    #expect(out.zoom == 1)
    #expect(stations.allSatisfy { CGRect(origin: .zero, size: out.size).contains(out.point($0.x, $0.y)) })
  }

  /// No stations to frame: the fitted view.
  @Test func aPlaceCardWithoutStationsStartsFitted() {
    let start = Viewport.placeStart(size: Self.phone.size, insets: Self.phone.insets, stations: [])
    #expect(start.zoom == 1 && start.center == .zero)
  }

  /// A network spread past the unit square's corners would fit under 1×: it starts at the fitted view, as the web's
  /// `spread` case.
  @Test func aSpreadOutNetworkStartsFitted() {
    let spread = [-1, -0.9, 0.9, 1].flatMap { x in [-1.0, 1].map { NetworkMapStation(name: "\(x),\($0)", x: x, y: $0) } }
    let start = Viewport.placeStart(size: Self.phone.size, insets: Self.phone.insets, stations: spread)
    #expect(start == Viewport(size: Self.phone.size, insets: Self.phone.insets))
  }

  /// Stations on one horizontal line: the flat axis doesn't limit the zoom, the width alone frames them.
  @Test func aFlatNetworkIsFramedOnItsSpreadAxis() {
    let line = [-0.5, 0, 0.5].map { NetworkMapStation(name: "\($0)", x: $0, y: 0.2) }
    let start = Viewport.placeStart(size: Self.phone.size, insets: Self.phone.insets, stations: line)
    let fit = (Self.phone.clear.width - Theme.Station.mapFeather) / Self.phone.fittedScale
    #expect(abs(start.zoom - min(fit, start.maxZoom)) < 1e-9)
  }

  static func revealRoundels(_ viewport: Viewport, answer: String, pick: String?) -> [StationMap.Layout.Roundel] {
    let index = { (name: String) in Self.map.stations.firstIndex { $0.name == name }! }
    let roundels = PlaceMap.revealRoundels(
      Self.map, viewport: viewport, answer: index(answer), pick: pick.map(index), hidden: [],
      measure: .system(.large)
    )
    return roundels.served + roundels.others
  }

  /// Spec 057 N13: a revealed place card at 1× labels no line (none crosses the clear area's edge).
  @Test func theOverviewRevealHasNoRoundels() {
    let viewport = Self.phone.framing(answer: Self.station("La Défense"), pick: nil)
    #expect(viewport.zoom == 1)
    #expect(Self.revealRoundels(viewport, answer: "La Défense", pick: nil).isEmpty)
  }

  /// Spec 057 N11, N13: a zoomed reveal (Pont de Neuilly, picked La Défense) labels the lines running out of the clear
  /// area, the answer's 1 first, a badge's width from the answer and clear of every label; the answer, the pick and
  /// the roundels lie inside the clear area, out of the fades (spec 061 N5).
  @Test func aZoomedRevealLabelsTheLinesRunningOutOfIt() throws {
    let answer = Self.station("Pont de Neuilly"), pick = Self.station("La Défense")
    let viewport = Self.phone.framing(answer: answer, pick: pick)
    #expect(viewport.zoom > 1)
    let roundels = Self.revealRoundels(viewport, answer: "Pont de Neuilly", pick: "La Défense")
    let target = Self.map.stations.firstIndex { $0.name == "Pont de Neuilly" }!
    let labels = PlaceMap.drawnLabels(
      Self.map, layout: viewport.labelLayout(start: viewport), target: nil, names: [], answer: target,
      pick: Self.map.stations.firstIndex { $0.name == "La Défense" }, hidden: [], roundels: [], measure: .system(.large)
    )
    let boxes = [labels.answer, labels.pick].compactMap { $0?.box(in: viewport) }
      + labels.places.flatMap { $0.boxes(in: viewport) }
    let center = viewport.point(answer.x, answer.y)
    #expect(viewport.clear.contains(center) && viewport.clear.contains(viewport.point(pick.x, pick.y)))
    for roundel in roundels {
      #expect(StationMap.Layout.distance(center, roundel.rect) >= 33, "\(roundel.line.line)")
      #expect(!boxes.contains { StationMap.overlaps($0, roundel.rect) }, "\(roundel.line.line)")
      #expect(viewport.clear.contains(roundel.rect), "\(roundel.line.line) in the fades")
    }
    // Line 3's west end (N13's olive fragment) is outside the iPhone's narrower frame.
    #expect(roundels.map(\.line.line) == ["1"])
  }

  /// Spec 057 N13: a revealed place card's roundels are placed once, on its settled framing; a pinch within 2 % keeps
  /// that view (no new placement), and once the map leaves it they are gone for the card, even back on it.
  @MainActor @Test func revealRoundelsArePlacedOnceAndGoForGood() {
    let settled = Self.phone.framing(answer: Self.station("Pont de Neuilly"), pick: nil)
    var reveal = PlaceMap.RevealStart()
    reveal.settle(on: settled, revealed: true)
    let cache = PlaceMap.RoundelCache()
    var placements = 0
    var pinch = settled
    for _ in 0..<4 {
      pinch = pinch.zoomed(by: 1.004, at: CGPoint(x: 171, y: 240))
      reveal.track(pinch)
      #expect(reveal.view == settled)
      _ = cache.roundels(reveal.view!, textSize: .large) {
        placements += 1
        return ([], [])
      }
    }
    #expect(placements == 1)
    reveal.track(pinch.zoomed(by: 1.01, at: CGPoint(x: 171, y: 240)))
    #expect(reveal.hasMoved && reveal.view == nil)
    reveal.track(settled)
    #expect(reveal.view == nil)
  }

  /// No roundel view before the first layout or without an answer.
  @Test func revealRoundelsNeedALaidOutAnswer() {
    var reveal = PlaceMap.RevealStart()
    reveal.settle(on: Viewport(size: .zero), revealed: true)
    #expect(reveal.view == nil)
    reveal.settle(on: Self.phone, revealed: false)
    #expect(reveal.view == nil)
  }
}
