import Testing

@testable import DesignSystem

/// `PersonDescription` (spec 063): the shape is read from the writer's punctuation, the words are never changed.
struct PersonDescriptionTests {
  @Test func spacedDashSplitsHeadlineFromDetails() {
    let shape = PersonDescription("Head of Platform, Northern Europe, Copenhagen. — Previously ran developer relations "
      + "at Contoso (2019–2024); joined Fabrikam in Sep 2025.")
    #expect(shape.headline == "Head of Platform, Northern Europe, Copenhagen.")
    #expect(shape.details == ["Previously ran developer relations at Contoso (2019–2024)", "joined Fabrikam in Sep 2025."])
  }

  @Test func semicolonsAndSentencesBecomeLines() {
    let shape = PersonDescription("Staff Engineer, Payments, Oslo. — Works on the ledger: refunds, payouts and "
      + "reconciliation; runs the on-call rota. Mentors two new hires.")
    #expect(shape.details == ["Works on the ledger: refunds, payouts and reconciliation", "runs the on-call rota.",
                              "Mentors two new hires."])
  }

  @Test func withoutDashTheFirstSentenceIsTheHeadline() {
    let shape = PersonDescription("Product designer at Northwind, Lisbon. Leads the onboarding redesign.")
    #expect(shape.headline == "Product designer at Northwind, Lisbon.")
    #expect(shape.details == ["Leads the onboarding redesign."])
  }

  @Test func spacedEnDashIsNoSeparator() {
    #expect(PersonDescription("Board member 2019 – 2024 at the Oslo rowing club").headline == nil)
  }

  @Test func shortOrUnshapedTextStaysOneParagraph() {
    #expect(PersonDescription("Pastry chef, Lyon.").headline == nil)
    #expect(PersonDescription("runs the bakery on the corner of Elm Street and sings in the choir every Sunday")
      .headline == nil)
    #expect(PersonDescription("Head of Sales, Oslo.\nAsk about the Q3 plan.").headline == nil)
  }

  @Test func abbreviationsAndInitialsDontEndASentence() {
    #expect(PersonDescription("Works with Dr. Moreau at St. Anne hospital in Lyon").headline == nil)
    #expect(PersonDescription("Reports to J. Smith on the platform team, Berlin").headline == nil)
  }

  @Test func longFirstSentenceIsNoHeadline() {
    let first = String(repeating: "word ", count: 20) + "end."
    #expect(PersonDescription(first + " Second sentence here.").headline == nil)
  }

  @Test func onlyTheSeparatorsAreDropped() {
    let shape = PersonDescription("Chef, Lyon — bakes bread, cakes, etc.; teaches classes...")
    #expect(shape.headline == "Chef, Lyon")
    #expect(shape.details == ["bakes bread, cakes, etc.", "teaches classes..."])
  }

  @Test func strayPunctuationAtLineEndsIsDropped() {
    let shape = PersonDescription("Designer, Studio North: — - leads the brand work,; -; Projects: ; mentors juniors -")
    #expect(shape.headline == "Designer, Studio North")
    #expect(shape.details == ["leads the brand work", "Projects", "mentors juniors"])
    #expect(shape.details.map(PersonDescription.displayed) == ["Leads the brand work.", "Projects.", "Mentors juniors."])
  }

  @Test func aHeadlineOfOnlyPunctuationIsNoHeadline() {
    #expect(PersonDescription(":, — runs the bakery on the corner of Elm Street").headline == nil)
  }

  @Test func innerPunctuationAndRangesStay() {
    let shape = PersonDescription("Analyst, Oslo — covers 2019 - 2024: rates, FX; e-mail first")
    #expect(shape.details == ["covers 2019 - 2024: rates, FX", "e-mail first"])
    #expect(PersonDescription("Board member 2019 - 2024 at the Oslo rowing club").headline == nil)
  }

  @Test func linesAreDrawnAsSentences() {
    #expect(PersonDescription.displayed("also mentors two new hires.") == "Also mentors two new hires.")
    #expect(PersonDescription.displayed("runs the on-call rota") == "Runs the on-call rota.")
    #expect(PersonDescription.displayed("iOS lead") == "iOS lead.")
    #expect(PersonDescription.displayed("(2019–2024) contractor?") == "(2019–2024) contractor?")
    #expect(PersonDescription.displayed("teaches classes...") == "Teaches classes...")
  }
}
