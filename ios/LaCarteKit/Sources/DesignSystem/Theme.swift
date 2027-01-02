import SwiftUI

/// Design tokens. Reference: docs/design-system.md (Vyst-inspired: quiet, warm, one thing on screen).
public enum Theme {
  /// Warm off-white paper / soft charcoal / deep green.
  public static let background = ThemeColor(light: 0xF9FAF5, dark: 0x1A1A1A, forest: 0x0E1913)
  /// Raised elements: buttons, list rows.
  public static let surface = ThemeColor(light: 0xFFFFFF, dark: 0x252525, forest: 0x16241B)
  public static let ink = ThemeColor(light: 0x1C1C1C, dark: 0xF2F2F0, forest: 0xEEF2EC)
  public static let secondaryInk = ThemeColor(light: 0x9D9D9B, dark: 0x8A8A88, forest: 0x83938A)
  /// A switch's on track: ink in light, systemGray in dark and forest, where an ink track hides the white knob (spec 041).
  public static let switchTrack = ThemeColor(light: 0x1C1C1C, dark: 0x8E8E93, forest: 0x8E8E93)
  /// Text that steps back once something else takes the ink, but must stay readable: every question after its
  /// answer is revealed (spec 017 #16, #17, #18). Large-text AA on `background`: 3.3:1 light, 5.0:1 dark, 5.6:1 forest.
  public static let recededInk = ThemeColor(light: 0x8A8A88, dark: 0x8A8A88, forest: 0x83938A)
  public static let hairline = ThemeColor(
    light: .black.opacity(0.08), dark: .white.opacity(0.08), forest: .white.opacity(0.08)
  )
  /// Accent pink (#ED6E8C), in **small amounts** only: the logo's line outside the card, the text
  /// cursor/selection, the widget's pending-today ring. Never backgrounds, large fills, body text or buttons.
  /// Light uses the darker #B8325A so it stays legible on paper (5.5:1 on background, AA for text).
  public static let accent = ThemeColor(light: 0xB8325A, dark: 0xED6E8C, forest: 0xED6E8C)

  public enum Spacing {
    /// A caption tight under its sample (gallery swatches, logo sizes).
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 16
    public static let l: CGFloat = 24
    public static let xl: CGFloat = 40
  }

  public enum Radius {
    public static let row: CGFloat = 12
    /// A person's photo on the card face (spec 014d), continuous corners.
    public static let photo: CGFloat = 20
  }

  /// A person's photo (spec 014): circles in the deck row and the editor, a 4:5 portrait on the card face.
  public enum Photo {
    public static let thumbnail: CGFloat = 44
    public static let preview: CGFloat = 88
    /// Width of the card-face photo; `cardCompact` at accessibility text sizes.
    public static let card: CGFloat = 240
    public static let cardCompact: CGFloat = 160
  }

  /// Calm, ease-in-out, nothing bounces. Every use has a Reduce Motion variant (a fade or nothing).
  public enum Motion {
    /// Fades, reveals, row changes.
    public static let standard = Animation.easeInOut(duration: 0.25)
    /// A person card's text prompt moving into its revealed composition (spec 014d).
    public static let reveal = Animation.smooth(duration: 0.35)
    /// The logo drawing itself in (launch, empty screens).
    public static let logoDrawIn = Animation.timingCurve(logoDrawInCurve.curve, duration: logoDrawInCurve.duration)
    /// The launch mark's card laying itself flat from its 3D tilt, alongside `logoDrawIn`: a gentle start, a long
    /// ease-out landing, no overshoot.
    public static let logoTilt = Animation.timingCurve(logoTiltCurve.curve, duration: logoTiltCurve.duration)
    /// The curves behind `logoDrawIn` and `logoTilt`, so renders can draw any frame of the launch mark.
    static let logoDrawInCurve = (curve: UnitCurve.easeInOut, duration: 0.9)
    static let logoTiltCurve = (
      curve: UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.4, y: 0), endControlPoint: UnitPoint(x: 0.2, y: 1)),
      duration: 1.0
    )
    /// One half of the loading mark's loop (write, then erase).
    public static let loadingPulse = Animation.easeInOut(duration: 0.8)
    /// The caught-up logo turning into the memory chart (spec 035): release, morph, reveal in one ease-in-out drive.
    public static let curvesMorph = Animation.easeInOut(duration: 1.0)
  }

  /// Study's back swipe (spec 038), drawn as UIKit's navigation pop: the newer screen slides off to the right with a
  /// soft shadow on its left edge, over the older one coming in from the left under a dim that fades.
  public enum Pop {
    /// Where the older screen starts, as a share of the width to the left.
    public static let parallax: CGFloat = 0.3
    /// Over the older screen at the start of a pop. Darker on dark backgrounds, where a light dim doesn't show.
    public static let dim = ThemeColor(light: .black.opacity(0.1), dark: .black.opacity(0.4), forest: .black.opacity(0.4))
    /// The newer screen's edge shadow, darkest against its edge.
    public static let shadow = ThemeColor(
      light: .black.opacity(0.12), dark: .black.opacity(0.45), forest: .black.opacity(0.45)
    )
    public static let shadowWidth: CGFloat = 10
    /// The strip along the screen's left edge where a pan is the back swipe, never a map's pan.
    public static let edge: CGFloat = 20
    static let duration = 0.35

    /// The release: no bounce. `initialVelocity` is the finger's speed as a share of the distance left per second;
    /// capped at the spring's own rate, so a fast flick never carries a screen past its place.
    public static func animation(initialVelocity: Double = 0) -> Animation {
      .interpolatingSpring(duration: duration, bounce: 0, initialVelocity: min(max(initialVelocity, 0), 2 * .pi / duration))
    }
  }

  /// A station card (spec 039 "Design notes", docs/design-system.md "Content colours"): a line strip, or a station's
  /// roundels. Line colours are content (`Color(hex:)`), never tokens; everything else here is. Sizes are at the
  /// default text size: roundels, the dot column and rows scale with Dynamic Type, the stroke, dots and rings don't.
  public enum Station {
    /// The strip's column, centred in the card; its width never depends on the labels.
    public static let maxWidth: CGFloat = 340
    public static let stroke: CGFloat = 6
    public static let dot: CGFloat = 14
    /// The hidden stop's dot.
    public static let hiddenDot: CGFloat = 22
    public static let dotRing: CGFloat = 3.5
    /// A stop's row at least; a wrapped name grows it.
    public static let rowPitch: CGFloat = 56
    /// A terminus ("↑ La Défense") row at least.
    public static let terminusPitch: CGFloat = 44
    /// The strip's roundel, also the dot column's width; a lines card's roundels; the editor's.
    public static let roundel: CGFloat = 36
    public static let roundelLarge: CGFloat = 44
    public static let roundelSmall: CGFloat = 28
    /// A capsule roundel's ("3bis") side padding, at `roundel` size.
    public static let capsulePadding: CGFloat = 11
    /// A lines card's empty roundel.
    public static let emptyRing: CGFloat = 1.5
    /// Between a lines card's station name and its roundels.
    public static let linesGap = Spacing.l + Spacing.xs
    /// Stop names: regular, so the "?" is the screen's one strong weight.
    public static let stopFont = Font.title3
    public static let hiddenFont = Font.cardFace
    public static let revealedFont = Font.cardFaceSmall
    public static let terminusFont = Font.subheadline
    public static let roundelFont = Font.system(.title3, weight: .semibold)
    public static let roundelLargeFont = Font.system(.title2, weight: .semibold)
    public static let roundelSmallFont = Font.system(.subheadline, weight: .semibold)

    // The station map (spec 049 "Design notes"): a `maxWidth` square, fixed geometry; only its labels scale.
    /// A line's stroke; a shared edge's lines sit this far apart, centre to centre.
    public static let mapStroke: CGFloat = 5
    /// The `background` casing on each side of an edge's strokes, so a line always meets paper.
    public static let mapCasing: CGFloat = 1.5
    public static let mapDot: CGFloat = 12
    public static let mapInterchange: CGFloat = 14
    public static let mapTarget: CGFloat = 26
    /// A dot's ring in its line's colour, an interchange's in `ink`.
    public static let mapRing: CGFloat = 3
    public static let mapTargetRing: CGFloat = 4
    /// A lines card's neutral dot ring (`secondaryInk`): no line colour gives a line away.
    public static let mapNeutralRing: CGFloat = 2.5
    public static let mapRoundel: CGFloat = 20
    public static let mapRoundelFont = Font.caption.weight(.semibold)
    /// The fade band around the window: −1…1 maps into the square inset by it.
    public static let mapFade: CGFloat = 20
    /// Every map's fade on each of its four sides (spec 061), and a square map's roundel inset (spec 057 N7, N11): its
    /// roundels sit where the lines cross this far in.
    public static let mapFeather: CGFloat = 40
    /// A feather's outermost points stay fully clear: a ramp from the very edge leaves a percent or two of the drawing in
    /// the last pixel column, off the paper (spec 061 AC 6).
    public static let mapFeatherLip: CGFloat = 1
    /// Between a dot's ring and its label.
    public static let mapLabelGap: CGFloat = 4
    /// What a label keeps clear of other dots, roundels and labels.
    public static let mapLabelClearance: CGFloat = 4
    /// How much of other lines' strokes may lie inside a neighbour label crossed through its middle, × its height.
    public static let mapLabelCrossing: CGFloat = 1.5
    /// A label's first and last letter: this many label heights wide at either end of its glyph box.
    public static let mapLabelEnd: CGFloat = 0.4
    /// Its own lines may pass above or below a first or last letter: this many label heights off the box's top and
    /// bottom.
    public static let mapLabelEndInset: CGFloat = 0.2
    public static let mapHalo: CGFloat = 2
    /// A neighbour's name on the zoomable map (spec 052): the target's ring stays this much farther from it than the
    /// name's own dot's ring, so it never reads as the answer.
    public static let mapNameTargetMargin: CGFloat = 12
    /// A lines card's revealed dot on none of the drawn lines.
    public static let mapOffLineDot = 0.3
    public static let mapRoad: CGFloat = 3
    /// Station names to read.
    public static let mapLabelFont = Font.footnote
    /// A landmark's name (spec 066): a station name's size, semibold, so weight and colour tell them apart.
    public static let mapLandmarkFont = Font.footnote.weight(.semibold)
    /// Landmarks' badge and name (spec 066): a muted ochre, no Paris line colour nor an ink, 4.7:1 on `background`
    /// in light, 8.1:1 in dark and forest.
    public static let mapLandmark = ThemeColor(light: 0x8A6A2E, dark: 0xCFAE6E, forest: 0xCFAE6E)
    /// Base layers: parks and roads 1.13–1.29:1 against `background`, far below every line colour (water: `mapSea`).
    public static let mapPark = ThemeColor(light: 0xE3EBD9, dark: 0x202A20, forest: 0x132A1C)
    public static let mapRoadColor = ThemeColor(light: 0xECECE6, dark: 0x2A2A2A, forest: 0x1A2A21)

    // The place map (spec 051 "Design notes"): the whole network, panned and zoomed. Sizes never scale with the
    // geometry; the ranges step along `placeSize(_:zoom:)`, as Maps thickens roads when you zoom in.
    public static let placeMaxZoom: CGFloat = 16
    /// Landmarks show from this zoom on, so the fitted view isn't crowded.
    public static let placeMinPlaceZoom: CGFloat = 3
    /// A line's stroke; a shared edge's lines sit this far apart, centre to centre.
    public static let placeStroke: ClosedRange<CGFloat> = 2...5
    /// The paper casing on each side of an edge's strokes.
    public static let placeCasing: ClosedRange<CGFloat> = 1...1.5
    public static let placeRoad: ClosedRange<CGFloat> = 0.75...3
    /// Every station's dot, all alike: no size or colour singles one out before the reveal.
    public static let placeDot: ClosedRange<CGFloat> = 3...12
    public static let placeDotRing: ClosedRange<CGFloat> = 0.75...2.5
    /// The selected dot: solid `ink`, fixed at every zoom, lifted off the lines by a paper halo.
    public static let placeSelected: CGFloat = 16
    public static let placeSelectedHalo: CGFloat = 3
    /// A wrong pick's paper ×, on the receded selected mark.
    public static let placePickCross: CGFloat = 7
    public static let placePickCrossWidth: CGFloat = 1.5
    /// The room a landmark's name keeps around a station dot. 1, not 2: 2 dropped the Louvre at 6× on a phone,
    /// and the label's line box already leaves air above and below its glyphs.
    public static let placeDotClearance: CGFloat = 1
    /// A landmark's marker (spec 066): a continuous rounded square this wide at every zoom, under the station dots.
    public static let placeLandmark: CGFloat = 16
    public static let placeLandmarkCorner: CGFloat = 4.5
    /// Its `building.columns.fill` glyph, bold.
    public static let placeLandmarkGlyph: CGFloat = 9
    /// The paper around the marker, drawn as a stroke twice as wide under its fill.
    public static let placeLandmarkHalo: CGFloat = 1.5
    /// The room a landmark's badge (marker and halo) keeps from every station dot's outer edge: closer, it read as
    /// touching the dot. 3, not 4: 4 dropped the Louvre at ≈ 6.8× (spec 066 decision 4).
    public static let placeLandmarkDotMargin: CGFloat = 3
    /// The extra room a landmark and its name keep from the asked ring: closer, the name read as the answer's caption.
    public static let placeLandmarkRingMargin: CGFloat = 16
    /// A landmark's name prefers a side this far off every track's casing.
    public static let placeLandmarkTrackMargin: CGFloat = 2
    /// The room a label keeps around marks, other labels and (a revealed name) landmarks.
    public static let placeLabelClearance: CGFloat = 4
    /// Between a mark's outer edge and its revealed name.
    public static let placeLabelGap: CGFloat = 4
    public static let placeResultFont = Font.subheadline
    /// The card's paper while a pick waits for its confirming tap under Reduce Motion (else the screen inhales): one
    /// step deeper than `background`, never a hue.
    public static let placeTint = ThemeColor(light: 0xE8EBE1, dark: 0x252525, forest: 0x16241B)

    // Pending: Inhale (spec 051 design notes): while a pick waits, the whole screen draws in toward it and breathes.
    /// Behind the drawn-in screen in every theme: the black the system shows behind a sheet's parent.
    public static let placeBackdrop = ThemeColor(light: 0x000000, dark: 0x000000, forest: 0x000000)
    /// The drawn-in screen's 1 pt edge against the black (none in light, whose paper already separates); white 25 %
    /// under Increase Contrast.
    public static let placeRim = ThemeColor(light: .clear, dark: .white.opacity(0.13), forest: .white.opacity(0.13))
    public static let placeRimHighContrast = ThemeColor(
      light: .clear, dark: .white.opacity(0.25), forest: .white.opacity(0.25)
    )
    /// The drawn-in screen's corners: a display's (iPhone 14 Pro to 17 Pro: 55 to 62 pt). A fixed radius, not
    /// `ConcentricRectangle`: that one kept to the safe area under `ignoresSafeArea`, square at the top.
    public static let pendingScreenCorner: CGFloat = 58
    /// The screen's scale while held: the breath's deepest and shallowest points.
    public static let pendingInhaleScale: ClosedRange<CGFloat> = 0.963...0.973
    /// The ring round the pick that says where to tap: its diameter at the deepest breath, ×1.06 at the shallowest.
    public static let pendingRing: CGFloat = 34
    public static let pendingRingWidth: CGFloat = 1.5

    /// The place map's size at `zoom`: the range's bottom at 1×, its top at `maxZoom`, log-linear between (4× is
    /// halfway on the Paris network), held at the ends while a pinch rubber-bands past them. A geo map passes its own
    /// top (spec 056), so a stroke weighs the same at the same relative depth on every map.
    public static func placeSize(
      _ range: ClosedRange<CGFloat>, zoom: CGFloat, maxZoom: CGFloat = placeMaxZoom
    ) -> CGFloat {
      let t = min(max(log2(zoom) / log2(maxZoom), 0), 1)
      return range.lowerBound + (range.upperBound - range.lowerBound) * t
    }

    // The geo map (spec 056 "Design notes", revision 2): a line map in the metro language, no fills, fixed widths.
    /// Water on every map (lakes, the Seine, canals): flat on a city base (spec 057 N6), with a `geoShore` of
    /// `mapCoast` round France's and the world's lakes.
    public static let mapSea = ThemeColor(light: 0xC2D6E2, dark: 0x263846, forest: 0x18393A)
    /// The coast, the one strong line (3.1 / 7.2 / 5.8:1 on `background`).
    public static let mapCoast = ThemeColor(light: 0x6E93AC, dark: 0x86ABC6, forest: 0x6A9C97)
    /// Rivers: second to the coast, above the borders (dark lifted to 3.1:1 so a river reads over a border).
    public static let mapRiver = ThemeColor(light: 0x8AAEC4, dark: 0x4A6C88, forest: 0x2F6461)
    /// Land borders, the quietest line (1.8 / 2.3 / 2.1:1); `secondaryInk` under Increase Contrast.
    public static let mapBorder = ThemeColor(light: 0xBDBDB7, dark: 0x555553, forest: 0x3D5044)
    /// Visible widths, pt, fixed (not on `placeSize`'s curve). The coast is stroked at twice its width under the
    /// land's paper fill, so only its sea-side half shows.
    public static let geoCoast: CGFloat = 2.75
    public static let geoRiver: CGFloat = 1.5
    public static let geoBorder: CGFloat = 1.25
    public static let geoShore: CGFloat = 1.5
    /// A map card's fades (spec 061): `mapFeather` on all four sides, its full-width frame included.
    public static let mapCardFades = EdgeInsets(top: mapFeather, leading: mapFeather, bottom: mapFeather, trailing: mapFeather)
    /// Landmark markers and labels (spec 057 N10, 061 N5, 066: the 049 square's) and a station map card's offered names (061 N5) lie
    /// this far inside a map's frame, a fade included: out of the fade's outer half.
    public static let placeLandmarkInset = Spacing.l
    /// The cap on every map card's map frame height (spec 061 N12): the frame takes what the stage leaves, up to this
    /// (past it a portrait map reads as a poster), never under `mapCardMinHeight`.
    public static let mapCardHeight: CGFloat = 520
    public static let mapCardMinHeight: CGFloat = 240
    /// A map card's station name → its line badges: one header (spec 061).
    public static let mapTitleGap = Spacing.m
    /// Title → map, and map → answer (054, 061).
    public static let placeMapGap = Spacing.l
    public static let placeAnswerGap = Spacing.l
    /// A map card's headroom over its title box, so the station name keeps clear of the top bar (spec 061 N12).
    public static let placeTitleHeadroom = Spacing.l - Spacing.xs
  }

  /// The memory chart (spec 035, docs/design-system.md "Memory chart"): thin lines, no grid, the lead line pink.
  public enum Chart {
    /// Plot height as a share of its width (4:3).
    public static let aspect: CGFloat = 3 / 4
    /// The lead line (the card just reviewed, `accent`).
    public static let leadWidth: CGFloat = 2
    /// Today's other lines: `ink` at `lineOpacity`.
    public static let lineWidth: CGFloat = 1
    public static let lineOpacity = 0.35
    /// Older cards' lines in the all-cards chart (their current decay only), see `olderLayerOpacity(isDark:)`.
    public static let olderWidth: CGFloat = 0.5
    /// The prediction (after now) is the same line at this share of its own opacity: lighter, never dashed.
    public static let predictionOpacity = 0.55
    /// The "Now" hairline: `secondaryInk` at this opacity.
    public static let nowWidth: CGFloat = 0.75
    public static let nowOpacity = 0.5
    /// Lifts the caught-up group toward the optical centre (~45 % of the screen) while the chart shows.
    public static let liftAbove: CGFloat = 120
    /// Empty plot below the y floor (the lowest value), so no line runs along the plot's edge or into the low label.
    public static let floorMargin: CGFloat = 12

    /// Older lines are stroked at `olderStrandOpacity` into one layer drawn at `olderLayerOpacity`, so a crossing
    /// darkens a little and thousands of lines never pile up past the layer's tone. Dark and forest show light lines
    /// louder, so their layer gets 60 %.
    public static let olderStrandOpacity = 0.35
    public static func olderLayerOpacity(isDark: Bool) -> Double {
      isDark ? 0.12 : 0.2
    }
    /// Older lines fade in over this leftmost share of the plot, so those entering at the window's start don't stack
    /// into a flat shelf along 100 %.
    public static let olderEntryFade: CGFloat = 0.15
  }
}

/// How the app looks, picked in Settings (spec 004). `system` follows the device.
public enum AppTheme: String, CaseIterable, Sendable {
  case system, light, dark, forest

  /// The defaults key it is stored under (App Group suite), shared by Settings and the widget.
  public static let storageKey = "theme"
}

/// A token that resolves itself from the environment (`\.appTheme` + `colorScheme`), so themes need no globals.
public struct ThemeColor: ShapeStyle {
  let light: Color
  let dark: Color
  let forest: Color

  public func resolve(in environment: EnvironmentValues) -> Color {
    if environment.appTheme == .forest { return forest }
    return environment.colorScheme == .dark ? dark : light
  }
}

extension ThemeColor {
  init(light: UInt32, dark: UInt32, forest: UInt32) {
    self.init(light: Color(hex: light), dark: Color(hex: dark), forest: Color(hex: forest))
  }
}

extension EnvironmentValues {
  @Entry public var appTheme: AppTheme = .system
}

extension View {
  /// Applies the theme: sets `\.appTheme` and the window's interface style (status bar, keyboard, open sheets).
  public func appTheme(_ theme: AppTheme) -> some View {
    environment(\.appTheme, theme)
      .background(WindowStyle(style: theme.interfaceStyle))
  }
}

extension Theme {
  /// `.tint` doesn't reach the navigation bar's search field cursor (iOS 27), so it's set through UIKit.
  /// Forest is dark-styled and shares dark's accent, so light/dark traits are enough. Called by `RootView`.
  @MainActor public static func tintSearchFields() {
    UISearchTextField.appearance().tintColor = UIColor { traits in
      UIColor(traits.userInterfaceStyle == .dark ? accent.dark : accent.light)
    }
  }
}

extension AppTheme {
  fileprivate var interfaceStyle: UIUserInterfaceStyle {
    switch self {
    case .system: .unspecified
    case .light: .light
    case .dark, .forest: .dark
    }
  }
}

/// Sets the window's `overrideUserInterfaceStyle`: unlike `preferredColorScheme(nil)`, going back to
/// `.unspecified` also resets sheets that are already presented.
private struct WindowStyle: UIViewRepresentable {
  let style: UIUserInterfaceStyle

  func makeUIView(context: Context) -> StyleView { StyleView() }

  func updateUIView(_ view: StyleView, context: Context) {
    view.style = style
  }

  final class StyleView: UIView {
    var style = UIUserInterfaceStyle.unspecified {
      didSet { window?.overrideUserInterfaceStyle = style }
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      window?.overrideUserInterfaceStyle = style
    }
  }
}

/// Text styles, not fixed sizes, so every style scales with Dynamic Type (sizes below are the defaults).
extension Font {
  /// The single word / phrase in the middle of the screen. 34pt.
  public static let cardFace = CardFont.cardFace.font
  /// A card question of 25–60 characters. 28pt.
  public static let cardFaceMedium = CardFont.cardFaceMedium.font
  /// A long card question (> 60 characters or a line break), the smallest a question gets. 22pt.
  public static let cardFaceSmall = CardFont.cardFaceSmall.font
  /// A short answer under a question that isn't long, the largest an answer gets. 22pt.
  public static let cardAnswer = CardFont.cardAnswer.font
  /// 28pt.
  public static let screenTitle = Font.system(.title, weight: .bold)
  /// 13pt.
  public static let meta = Font.footnote
}

/// A card text size as a text style and weight, which UIKit resolves too: Study lays a side's lines out in TextKit to
/// measure what SwiftUI draws (spec 017).
public struct CardFont: Hashable, Sendable {
  public static let cardFace = CardFont(style: .largeTitle, weight: .medium)
  public static let cardFaceMedium = CardFont(style: .title, weight: .medium)
  public static let cardFaceSmall = CardFont(style: .title2, weight: .medium)
  public static let cardAnswer = CardFont(style: .title2, weight: .regular)
  public static let body = CardFont(style: .body, weight: .regular)
  /// A person description's detail lines on the answer side (spec 063).
  public static let subheadline = CardFont(style: .subheadline, weight: .regular)

  let style: Font.TextStyle
  let weight: Font.Weight

  public var font: Font { .system(style, weight: weight) }

  /// The same font at a given text size. Card text is regular or medium only.
  public func uiFont(_ size: DynamicTypeSize) -> UIFont {
    let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
    let pointSize = UIFont.preferredFont(forTextStyle: uiStyle, compatibleWith: traits).pointSize
    return .systemFont(ofSize: pointSize, weight: weight == .medium ? .medium : .regular)
  }

  private var uiStyle: UIFont.TextStyle {
    switch style {
    case .largeTitle: .largeTitle
    case .title: .title1
    case .title2: .title2
    case .title3: .title3
    case .headline: .headline
    case .subheadline: .subheadline
    case .body: .body
    case .callout: .callout
    case .footnote: .footnote
    case .caption: .caption1
    case .caption2: .caption2
    @unknown default: .body
    }
  }
}

/// Size of a card's text from its length (spec 017): a word stays big, a paragraph is smaller. Character counts,
/// so the size never changes with the width or while editing. (Alignment follows rendered lines, in Study.)
public enum CardText {
  public static let shortLimit = 24
  public static let longLimit = 60

  /// More than `longLimit` characters or a line break, surrounding whitespace not counted.
  public static func isLong(_ text: String) -> Bool {
    let text = trimmed(text)
    return text.count > longLimit || text.contains(where: \.isNewline)
  }

  /// The question depends only on itself: it's shown before the answer, so it must not hint at it.
  public static func promptFont(_ prompt: String) -> CardFont {
    if isLong(prompt) { return .cardFaceSmall }
    return isShort(prompt) ? .cardFace : .cardFaceMedium
  }

  /// A tier below the question, never above it: a short answer under a leading (3+-line) question takes
  /// `.cardFaceSmall`, as a one-word answer at `.cardAnswer` read as a caption under a paragraph (#16). Under a
  /// centred question, however long, the answer keeps its own tier.
  public static func answerFont(_ answer: String, questionLeads: Bool) -> CardFont {
    guard isShort(answer) else { return .body }
    return questionLeads ? .cardFaceSmall : .cardAnswer
  }

  private static func isShort(_ text: String) -> Bool {
    !isLong(text) && trimmed(text).count <= shortLimit
  }

  private static func trimmed(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

extension Color {
  /// A line's colour from the data (`#RRGGBB`, validated by the server, spec 039 V3); anything else reads as black.
  public init(hex: String) {
    self.init(hex: UInt32(hex.dropFirst(), radix: 16) ?? 0)
  }

  fileprivate init(hex: UInt32) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255
    )
  }
}
