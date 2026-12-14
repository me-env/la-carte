import APIClient
import CoreGraphics
import Testing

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

  /// The design notes' label rule, the web's `revealLabels` cases.
  @Test func theAnswersNameGoesRightThePicksAwayFromIt() {
    let size = CGSize(width: 60, height: 14)
    let answer = PlaceMap.LabelMark(center: CGPoint(x: 100, y: 200), diameter: 26, size: size)
    let pick = PlaceMap.LabelMark(center: CGPoint(x: 140, y: 160), diameter: 16, size: size)
    let labels = PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: pick)
    #expect(labels.answer == CGRect(origin: CGPoint(x: 117, y: 193), size: size))
    // The answer's name is on the right: the pick's goes left, clear of it and of the target.
    #expect(labels.pick == CGRect(origin: CGPoint(x: 68, y: 153), size: size))
    // Left and right would cover the answer's name: the next side that is clear, above the pick.
    var close = pick
    close.center = CGPoint(x: 140, y: 195)
    #expect(
      PlaceMap.revealLabels(frame: Self.size, answer: answer, pick: close).pick
        == CGRect(origin: CGPoint(x: 110, y: 169), size: size)
    )
    // Near the right edge the answer's name goes left.
    var edge = answer
    edge.center = CGPoint(x: 330, y: 200)
    #expect(PlaceMap.revealLabels(frame: Self.size, answer: edge, pick: nil).answer == CGRect(origin: CGPoint(x: 330 - 17 - 60, y: 193), size: size))
  }
}
