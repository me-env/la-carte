import SwiftUI

/// The marks a place map draws over its base (spec 051), shared by the network's `PlaceMap` and a location card's
/// `GeoMap` (spec 056), on the card's current `paper`.
struct PlaceMarks {
  let paper: ThemeColor

  /// The selected dot or pin: solid `ink`, lifted off the map by a paper halo, fixed at every zoom.
  var selected: some View {
    ZStack {
      halo
      Circle().fill(Theme.ink).frame(width: Theme.Station.placeSelected, height: Theme.Station.placeSelected)
    }
  }

  /// The selected mark kept, receded, with a paper ×: never red, the rating is the user's judgement.
  var pick: some View {
    let arm = Theme.Station.placePickCross / 2
    return ZStack {
      halo
      Circle().fill(Theme.recededInk).frame(width: Theme.Station.placeSelected, height: Theme.Station.placeSelected)
      Path { path in
        path.move(to: CGPoint(x: -arm, y: -arm))
        path.addLine(to: CGPoint(x: arm, y: arm))
        path.move(to: CGPoint(x: arm, y: -arm))
        path.addLine(to: CGPoint(x: -arm, y: arm))
      }
      .offsetBy(dx: arm, dy: arm)
      .stroke(paper, style: StrokeStyle(lineWidth: Theme.Station.placePickCrossWidth, lineCap: .round))
      .frame(width: Theme.Station.placePickCross, height: Theme.Station.placePickCross)
    }
  }

  /// 049's target: an `ink` ring on paper.
  var target: some View {
    Circle().fill(paper)
      .overlay { Circle().strokeBorder(Theme.ink, lineWidth: Theme.Station.mapTargetRing) }
      .frame(width: Theme.Station.mapTarget, height: Theme.Station.mapTarget)
  }

  /// Landmark markers (spec 066) in these boxes: an ochre continuous rounded square on a paper halo, holding the one
  /// monument glyph for every landmark.
  static func drawLandmarks(_ context: inout GraphicsContext, _ boxes: [CGRect], paper: ThemeColor) {
    guard !boxes.isEmpty else { return }
    let glyph = context.resolve(
      Text(Image(systemName: "building.columns.fill"))
        .font(.system(size: Theme.Station.placeLandmarkGlyph, weight: .bold)).foregroundStyle(paper)
    )
    for box in boxes {
      let shape = Path(roundedRect: box, cornerRadius: Theme.Station.placeLandmarkCorner, style: .continuous)
      context.stroke(shape, with: .style(paper), lineWidth: 2 * Theme.Station.placeLandmarkHalo)
      context.fill(shape, with: .style(Theme.Station.mapLandmark))
      context.draw(glyph, at: CGPoint(x: box.midX, y: box.midY))
    }
  }

  /// A name in `color` on a paper halo of 16 offset copies.
  func name(_ name: String, color: ThemeColor) -> some View {
    let text = Text(name).font(Theme.Station.mapLabelFont)
    return text
      .foregroundStyle(color)
      .lineLimit(1)
      .fixedSize()
      .background {
        ZStack {
          ForEach(0..<16, id: \.self) { step in
            let angle = Double(step) * .pi / 8
            text
              .foregroundStyle(paper)
              .lineLimit(1)
              .fixedSize()
              .offset(x: Theme.Station.mapHalo * cos(angle), y: Theme.Station.mapHalo * sin(angle))
          }
        }
      }
  }

  /// `content` drawn centred on `rect` as pixels: a `Canvas` has no accessibility children, so the names, their halo
  /// copies and the roundels stay out of the tree (XCUITest still saw them under `accessibilityHidden`, as in 049).
  static func drawn<Content: View>(at rect: CGRect, @ViewBuilder _ content: () -> Content) -> some View {
    Canvas { context, _ in
      guard let symbol = context.resolveSymbol(id: 0) else { return }
      context.draw(symbol, at: CGPoint(x: rect.midX, y: rect.midY))
    } symbols: {
      content().tag(0)
    }
    .accessibilityHidden(true)
  }

  private var halo: some View {
    Circle().fill(paper)
      .frame(
        width: Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo,
        height: Theme.Station.placeSelected + 2 * Theme.Station.placeSelectedHalo
      )
  }

  /// Line roundels, each centred on its rect, fading in and out.
  @MainActor
  static func roundels(_ roundels: [StationMap.Layout.Roundel], reduceMotion: Bool) -> some View {
    ZStack {
      ForEach(roundels, id: \.line.line) { roundel in
        drawn(at: roundel.rect) {
          LineRoundel(line: roundel.line, size: Theme.Station.mapRoundel, font: Theme.Station.mapRoundelFont)
            .dynamicTypeSize(.large)
        }
        .transition(reduceMotion ? .identity : .opacity.animation(Theme.Motion.standard))
      }
    }
  }
}
