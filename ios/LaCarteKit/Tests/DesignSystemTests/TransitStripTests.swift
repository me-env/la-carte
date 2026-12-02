import APIClient
import Testing

@testable import DesignSystem

/// Spec 039 AC 19: the stroke runs past an end dot only towards a terminus label.
struct TransitStripTests {
  let line1 = TransitLine(line: "1", color: "#FFBE00", textColor: "#000000")

  @Test func aMiddleStationsStrokeRunsPastBothEndsToTheTermini() {
    let layout = TransitStrip.Layout(
      Transit(
        angle: .neighbours, network: "Paris metro", line: line1,
        stops: ["Palais Royal–Musée du Louvre", "Louvre–Rivoli", "Châtelet", "Hôtel de Ville", "Saint-Paul"],
        hidden: 2, from: "La Défense", to: "Château de Vincennes"
      )
    )
    #expect(layout.from == "La Défense")
    #expect(layout.to == "Château de Vincennes")
    #expect(layout.rows.map(\.isHidden) == [false, false, true, false, false])
    #expect(layout.rows.allSatisfy { $0.strokeAbove && $0.strokeBelow })
  }

  @Test func aTerminusEndsTheStrokeAtItsDot() {
    let layout = TransitStrip.Layout(
      Transit(
        angle: .neighbours, network: "Paris metro", line: line1,
        stops: ["La Défense", "Esplanade de La Défense", "Pont de Neuilly"], hidden: 0, to: "Château de Vincennes"
      )
    )
    #expect(layout.from == nil)
    #expect(layout.rows.map(\.strokeAbove) == [false, true, true])
    #expect(layout.rows.map(\.strokeBelow) == [true, true, true])
    #expect(layout.rows[0].isHidden)
  }

  @Test func bothTerminiOnTheStripEndTheStrokeAtBothEndDots() {
    let layout = TransitStrip.Layout(
      Transit(
        angle: .neighbours, network: "Paris metro",
        line: TransitLine(line: "3bis", color: "#82C8E6", textColor: "#000000"),
        stops: ["Gambetta", "Pelleport", "Saint-Fargeau", "Porte des Lilas"], hidden: 1
      )
    )
    #expect(layout.rows.map(\.strokeAbove) == [false, true, true, true])
    #expect(layout.rows.map(\.strokeBelow) == [true, true, true, false])
  }

  @Test func theAccessibilityLabelNamesTheLineDirectionAndStops() {
    let layout = TransitStrip.Layout(
      Transit(
        angle: .neighbours, network: "Paris metro", line: line1,
        stops: ["Palais Royal–Musée du Louvre", "Louvre–Rivoli", "Châtelet", "Hôtel de Ville", "Saint-Paul"],
        hidden: 2, from: "La Défense", to: "Château de Vincennes"
      )
    )
    #expect(
      layout.accessibilityLabel(revealed: false)
        == "Line 1, toward Château de Vincennes: Palais Royal–Musée du Louvre, Louvre–Rivoli, unknown station, "
        + "Hôtel de Ville, Saint-Paul"
    )
    #expect(layout.accessibilityLabel(revealed: true).contains("Louvre–Rivoli, Châtelet, Hôtel de Ville"))
  }

  /// With no terminus beyond it, the hidden stop is the line's end: the label must not name it as the direction.
  @Test func theAccessibilityLabelNeverNamesAHiddenEndStop() {
    let last = TransitStrip.Layout(
      Transit(
        angle: .neighbours, network: "Paris metro", line: line1,
        stops: ["Bérault", "Château de Vincennes"], hidden: 1, from: "La Défense"
      )
    )
    #expect(last.accessibilityLabel(revealed: false) == "Line 1: Bérault, unknown station")
    #expect(last.accessibilityLabel(revealed: true) == "Line 1, toward Château de Vincennes: Bérault, Château de Vincennes")

    let first = TransitStrip.Layout(
      Transit(
        angle: .neighbours, network: "Paris metro", line: line1,
        stops: ["La Défense", "Esplanade de La Défense"], hidden: 0, to: "Château de Vincennes"
      )
    )
    #expect(
      first.accessibilityLabel(revealed: false)
        == "Line 1, toward Château de Vincennes: unknown station, Esplanade de La Défense"
    )
  }
}
