// Spec 039 design prototype (design-lead): reference only, not compiled. It rendered docs/design/renders/039/ from
// ios/LaCarteKit/Tests/ScreenColorTests with a temporary StudyCardView hook. Style .a is the chosen one.
import APIClient
import ComposableArchitecture
import DesignSystem
import Foundation
import SwiftUI
import Testing

@testable import StudyFeature

// DESIGN PROTOTYPE (design-lead, spec 039): renders the strip options inside the real StudyView. Not for merge.

struct PLine {
  let line: String, color: UInt32, text: UInt32
  var fill: Color { Color(rgb: color) }
  var ink: Color { Color(rgb: text) }
}

extension Color {
  init(rgb: UInt32) {
    self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
              blue: Double(rgb & 0xFF) / 255)
  }
}

struct PTransit {
  let line: PLine, stops: [String], hidden: Int, from: String?, to: String?
}

enum StripStyle: String { case a, c }

struct PRoundel: View {
  let line: PLine
  var base: CGFloat = 36
  var font: Font = .title3.weight(.semibold)
  var empty = false
  @ScaledMetric(relativeTo: .headline) private var unit: CGFloat = 1

  var body: some View {
    let d = base * unit
    let label = Text(empty ? "?" : line.line).font(font).lineLimit(1).fixedSize()
    if empty {
      label.foregroundStyle(Theme.recededInk)
        .frame(width: d, height: d)
        .overlay(Circle().strokeBorder(Theme.recededInk, lineWidth: 1.5))
    } else if line.line.count > 2 {
      label.foregroundStyle(line.ink)
        .padding(.horizontal, d * 0.3)
        .frame(minWidth: d, minHeight: d)
        .background(Capsule().fill(line.fill))
        .fixedSize()
    } else {
      label.foregroundStyle(line.ink)
        .frame(width: d, height: d)
        .background(Circle().fill(line.fill))
    }
  }
}

/// Half or full stroke through a row, at the column's centre.
struct Segment: Shape {
  var top: Bool, bottom: Bool
  var topGap: CGFloat = 0, bottomGap: CGFloat = 0
  func path(in rect: CGRect) -> Path {
    var p = Path()
    let x = rect.midX
    if top { p.move(to: CGPoint(x: x, y: rect.minY + topGap)); p.addLine(to: CGPoint(x: x, y: rect.midY)) }
    if bottom { p.move(to: CGPoint(x: x, y: rect.midY)); p.addLine(to: CGPoint(x: x, y: rect.maxY - bottomGap)) }
    return p
  }
}

struct PStrip: View {
  let t: PTransit
  let revealed: Bool
  let style: StripStyle
  @ScaledMetric(relativeTo: .title3) private var pitch: CGFloat = 56
  @ScaledMetric(relativeTo: .subheadline) private var endPitch: CGFloat = 44
  @ScaledMetric(relativeTo: .headline) private var unit: CGFloat = 1
  let stroke: CGFloat = 6
  let gap: CGFloat = Theme.Spacing.m

  var column: CGFloat { 36 * unit }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      PRoundel(line: t.line)
        .frame(width: column)
        .padding(.bottom, t.from == nil ? Theme.Spacing.s : 0)
      if let from = t.from { endRow(from, isTop: true) }
      ForEach(Array(t.stops.enumerated()), id: \.offset) { i, name in
        stopRow(i, name)
      }
      if let to = t.to { endRow(to, isTop: false) }
    }
    .frame(maxWidth: 340, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity)
  }

  private func stopRow(_ i: Int, _ name: String) -> some View {
    let isHidden = i == t.hidden
    let first = i == 0, last = i == t.stops.count - 1
    let up = !first || t.from != nil
    let down = !last || t.to != nil
    let label: AnyView =
      if isHidden {
        AnyView(ZStack(alignment: .leading) {
          Text("?").font(.cardFace).foregroundStyle(Theme.ink).opacity(revealed ? 0 : 1)
          Text(name).font(.cardFaceSmall).foregroundStyle(Theme.ink).opacity(revealed ? 1 : 0)
        })
      } else {
        AnyView(Text(name).font(.title3).foregroundStyle(Theme.recededInk))
      }
    let dot: CGFloat = isHidden ? 22 : 14
    return label
      .fixedSize(horizontal: false, vertical: true)
      .padding(.leading, column + gap)
      .padding(.vertical, Theme.Spacing.s)
      .frame(minHeight: pitch, alignment: .leading)
      .background(alignment: .leading) {
        ZStack {
          Segment(top: up, bottom: down,
                  topGap: style == .c && first && t.from != nil ? 0 : 0)
            .stroke(t.line.fill, style: StrokeStyle(lineWidth: stroke, lineCap: .butt))
          Circle().fill(Theme.background)
            .overlay(Circle().strokeBorder(t.line.fill, lineWidth: 3.5))
            .frame(width: dot, height: dot)
        }
        .frame(width: column)
      }
  }

  private func endRow(_ name: String, isTop: Bool) -> some View {
    let text: String = style == .a ? (isTop ? "↑ " : "↓ ") + name : name
    return Text(text)
      .font(.subheadline)
      .foregroundStyle(Theme.recededInk)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.leading, column + gap)
      .padding(.vertical, Theme.Spacing.xs)
      .frame(minHeight: endPitch, alignment: .leading)
      .background(alignment: .leading) {
        ZStack {
          switch style {
          case .a:
            Segment(top: true, bottom: isTop)
              .stroke(t.line.fill, style: StrokeStyle(lineWidth: stroke, lineCap: .butt))
          case .c:
            // Terminus cap, then a break in the stroke: the stations not shown.
            Segment(top: !isTop, bottom: isTop, topGap: isTop ? 0 : 12, bottomGap: isTop ? 12 : 0)
              .stroke(t.line.fill, style: StrokeStyle(lineWidth: stroke, lineCap: .butt))
            Capsule().fill(t.line.fill).frame(width: 18, height: 6)
          }
        }
        .frame(width: column)
      }
  }
}

struct PLinesCard: View {
  let station: String, lines: [PLine], revealed: Bool
  var body: some View {
    VStack(spacing: Theme.Spacing.l + Theme.Spacing.xs) {
      Text(station).font(.cardFace).foregroundStyle(revealed ? Theme.recededInk : Theme.ink)
        .multilineTextAlignment(.center)
      HStack(spacing: Theme.Spacing.s) {
        ForEach(lines, id: \.line) { PRoundel(line: $0, base: 44, font: .title2.weight(.semibold), empty: !revealed) }
      }
    }
    .padding(.horizontal, Theme.Spacing.l)
    .frame(maxWidth: .infinity)
  }
}

enum Paris {
  static let l1 = PLine(line: "1", color: 0xFFBE00, text: 0x000000)
  static let l3b = PLine(line: "3bis", color: 0x6EC4E8, text: 0x000000)
  static let l4 = PLine(line: "4", color: 0xA0006E, text: 0xFFFFFF)
  static let l5 = PLine(line: "5", color: 0xFF7E2E, text: 0x000000)
  static let l3 = PLine(line: "3", color: 0x6E6E00, text: 0xFFFFFF)
  static let l7 = PLine(line: "7", color: 0xFA9ABA, text: 0x000000)
  static let l8 = PLine(line: "8", color: 0xE19BDF, text: 0x000000)
  static let l9 = PLine(line: "9", color: 0xB6BD00, text: 0x000000)
  static let l11 = PLine(line: "11", color: 0x704B1C, text: 0xFFFFFF)
  static let l13 = PLine(line: "13", color: 0x6EC4E8, text: 0x000000)
  static let l14 = PLine(line: "14", color: 0x62259D, text: 0xFFFFFF)

  static let cases: [(String, PTransit)] = [
    ("l1-chatelet", PTransit(line: l1, stops: ["Palais Royal–Musée du Louvre", "Louvre–Rivoli", "Châtelet", "Hôtel de Ville", "Saint-Paul"],
                             hidden: 2, from: "La Défense", to: "Château de Vincennes")),
    ("l1-bastille", PTransit(line: l1, stops: ["Hôtel de Ville", "Saint-Paul", "Bastille", "Gare de Lyon", "Reuilly–Diderot"],
                             hidden: 2, from: "La Défense", to: "Château de Vincennes")),
    ("l13-fourche", PTransit(line: l13, stops: ["Liège", "Place de Clichy", "La Fourche", "Guy Môquet", "Porte de Saint-Ouen"],
                             hidden: 2, from: "Châtillon–Montrouge", to: "Saint-Denis–Université")),
    ("l4-clignancourt", PTransit(line: l4, stops: ["Porte de Clignancourt", "Simplon", "Marcadet–Poissonniers"],
                                 hidden: 0, from: nil, to: "Bagneux–Lucie Aubrac")),
    ("l13-agnettes", PTransit(line: l13, stops: ["Mairie de Clichy", "Gabriel Péri", "Les Agnettes", "Asnières–Gennevilliers–Les Courtilles"],
                              hidden: 2, from: "Châtillon–Montrouge", to: nil)),
    ("l3bis-pelleport", PTransit(line: l3b, stops: ["Gambetta", "Pelleport", "Saint-Fargeau", "Porte des Lilas"],
                                 hidden: 1, from: nil, to: nil)),
    ("l14-chatelet", PTransit(line: l14, stops: ["Madeleine", "Pyramides", "Châtelet", "Gare de Lyon", "Bercy"],
                              hidden: 2, from: "Saint-Denis Pleyel", to: "Aéroport d'Orly")),
  ]
}

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LA_CARTE_RENDER_DIR"] != nil), .serialized)
struct TransitPrototype {
  static let looks = [
    Look(theme: .light, scheme: .light, palette: .light),
    Look(theme: .dark, scheme: .dark, palette: .dark),
    Look(theme: .forest, scheme: .dark, palette: .forest),
  ]

  static func state(revealed: Bool) -> StudyFeature.State {
    let date = Date(timeIntervalSince1970: 1_767_225_600)
    let card = Card(id: UUID(uuidString: "00000000-0000-0000-0000-000000000390")!, front: " ", back: " ",
                    due: date, createdAt: date, updatedAt: date)
    var s = StudyFeature.State()
    s.cards = IdentifiedArray(uniqueElements: [card])
    s.phase = .studying
    s.isRevealed = revealed
    return s
  }

  func shot(_ content: some View, _ name: String, revealed: Bool, looks: [Look] = Self.looks,
            size: DynamicTypeSize = .large) throws {
    for look in looks {
      let view = StudyView(store: Store(initialState: Self.state(revealed: revealed)) { EmptyReducer() })
        .environment(\.studyCardOverride, AnyView(content))
        .environment(\._accessibilityReduceMotion, true)
        .dynamicTypeSize(size)
      _ = try Screen(view, look, name: "t039-\(name)")
    }
  }

  @Test func strips() throws {
    for style in [StripStyle.a, .c] {
      for (name, t) in Paris.cases {
        for revealed in [false, true] {
          try shot(PStrip(t: t, revealed: revealed, style: style),
                   "\(style.rawValue)-\(name)-\(revealed ? "revealed" : "front")", revealed: revealed)
        }
      }
      let t = Paris.cases[0].1
      try shot(PStrip(t: t, revealed: false, style: style), "\(style.rawValue)-l1-chatelet-ax2", revealed: false,
               looks: [Self.looks[0]], size: .accessibility2)
      try shot(PStrip(t: Paris.cases[4].1, revealed: true, style: style), "\(style.rawValue)-l13-agnettes-xxxl",
               revealed: true, looks: [Self.looks[0]], size: .xxxLarge)
    }
  }

  @Test func linesCards() throws {
    let cases: [(String, String, [PLine])] = [
      ("chatelet", "Châtelet", [Paris.l1, Paris.l4, Paris.l7, Paris.l11, Paris.l14]),
      ("republique", "République", [Paris.l3, Paris.l5, Paris.l8, Paris.l9, Paris.l11]),
    ]
    for (name, station, lines) in cases {
      for revealed in [false, true] {
        try shot(PLinesCard(station: station, lines: lines, revealed: revealed),
                 "lines-\(name)-\(revealed ? "revealed" : "front")", revealed: revealed)
      }
    }
  }
}
