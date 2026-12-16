import APIClient
import CoreGraphics
import Foundation

/// A location card's geometry (spec 056 AC 22), pure so the web's `geoMap.ts` and the API's reference `geo.py` can
/// match it case for case on the shared fixtures (`api/tests/fixtures/geo/`).
public enum GeoMath {
  /// Mean Earth radius, for the great-circle distance.
  static let earthKm = 6371.0088

  /// The map's unit point of a position: equirectangular, `x` east, `y` down (decision 6).
  public static func project(_ map: AreaMap, lat: Double, lon: Double) -> CGPoint {
    CGPoint(
      x: (lon - map.lon0) * cos(map.lat0 * .pi / 180) / map.degPerUnit,
      y: (map.lat0 - lat) / map.degPerUnit
    )
  }

  public static func unproject(_ map: AreaMap, _ point: CGPoint) -> (lat: Double, lon: Double) {
    (map.lat0 - point.y * map.degPerUnit, map.lon0 + point.x * map.degPerUnit / cos(map.lat0 * .pi / 180))
  }

  /// The great-circle distance between two positions, in km.
  public static func haversineKm(_ a: (lat: Double, lon: Double), _ b: (lat: Double, lon: Double)) -> Double {
    let radians = Double.pi / 180
    let (lat1, lat2) = (a.lat * radians, b.lat * radians)
    let h =
      pow(sin((lat2 - lat1) / 2), 2) + cos(lat1) * cos(lat2) * pow(sin((b.lon - a.lon) * radians / 2), 2)
    return 2 * earthKm * asin(min(1, h.squareRoot()))
  }

  /// "0.4 km" under 10 km, else whole km with a thousands separator ("1,250 km"). Rounded to one decimal first, so
  /// 9.96 km is "10 km".
  public static func distanceText(_ km: Double) -> String {
    let km = (km * 10).rounded() / 10
    guard km >= 10 else { return String(format: "%.1f km", km) }
    return "\(Int(km.rounded()).formatted(.number.locale(Locale(identifier: "en_US")))) km"
  }

  /// The result line under a revealed place card (decision 9): "Right", "Close · 34 km away", "340 km away", or nil
  /// without a pin.
  public static func verdict(map: AreaMap, target: Geo, pick: CGPoint?) -> String? {
    guard let pick else { return nil }
    let km = haversineKm(unproject(map, pick), (target.lat, target.lon))
    if km <= map.rightKm { return "Right" }
    if km <= map.closeKm { return "Close · \(distanceText(km)) away" }
    return "\(distanceText(km)) away"
  }

  /// Whether the pin is "Right": the revealed card keeps no pick mark then (AC 15).
  public static func isRight(map: AreaMap, target: Geo, pick: CGPoint) -> Bool {
    haversineKm(unproject(map, pick), (target.lat, target.lon)) <= map.rightKm
  }

  /// A card's first view in a frame of `size`: centred on `start`, `start.halfWidth` units to the nearer edges, so
  /// zoom `1 / halfWidth`; the centre within −1…1, the zoom within 1…`maxZoom`.
  public static func startViewport(_ start: GeoStart, map: AreaMap, size: CGSize) -> PlaceMap.Viewport {
    PlaceMap.Viewport(
      size: size, zoom: 1 / start.halfWidth, center: CGPoint(x: start.x, y: start.y), maxZoom: map.maxZoom,
      clamp: .center
    )
    .clamped()
  }

  /// What a revealed map frames around the answer and the pick (decision 9).
  static let revealMargin = CGSize(width: 44, height: 64)

  /// The revealed view (decision 9), whatever the user did while the card was hidden: centred on the box around the
  /// answer and the pick at the largest zoom that keeps it `revealMargin` inside the frame, but never past the start
  /// zoom; the answer alone (right, or no pin) at the start zoom. Then the geo clamp.
  public static func revealViewport(
    size: CGSize, map: AreaMap, start: GeoStart, answer: CGPoint, pick: CGPoint?
  ) -> PlaceMap.Viewport {
    let startZoom = 1 / start.halfWidth
    let other = pick ?? answer
    let s = min(size.width, size.height) / 2
    func fit(_ half: CGFloat, _ margin: CGFloat, _ extent: CGFloat) -> CGFloat {
      extent == 0 ? .infinity : (half - margin) / (extent / 2 * s)
    }
    let fitZoom = min(
      max(
        min(
          fit(size.width / 2, revealMargin.width, abs(answer.x - other.x)),
          fit(size.height / 2, revealMargin.height, abs(answer.y - other.y))
        ), 1
      ), map.maxZoom
    )
    return PlaceMap.Viewport(
      size: size, zoom: min(fitZoom, startZoom),
      center: CGPoint(x: (answer.x + other.x) / 2, y: (answer.y + other.y) / 2), maxZoom: map.maxZoom, clamp: .center
    )
    .clamped()
  }

  /// A tap this close to the pin's centre confirms it (decision 8); farther, it moves the pin.
  public static func isOnPin(_ tap: CGPoint, pin: CGPoint, viewport: PlaceMap.Viewport) -> Bool {
    let mark = viewport.point(pin.x, pin.y)
    return hypot(mark.x - tap.x, mark.y - tap.y) <= PlaceMap.Viewport.hitRadius
  }
}
