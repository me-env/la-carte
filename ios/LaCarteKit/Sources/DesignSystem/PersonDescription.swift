import SwiftUI

/// A person's free-text description, laid out from its own punctuation (spec 063): the part before the first spaced
/// dash (or, without one, the first sentence) is the headline, the rest is split into short lines at "; " and at
/// sentence ends. The text itself is never changed beyond dropping those separators; a description that is already
/// short, has the writer's own line breaks, or has no separator stays one paragraph.
public struct PersonDescription: Equatable, Sendable {
  /// The role line, or nil when the description is kept as one paragraph.
  public let headline: String?
  /// The detail lines under the headline, in order; empty when the headline is all there is.
  public let details: [String]

  /// Longer than this, a first sentence isn't a role line.
  static let headlineLimit = 80
  /// Abbreviations whose period isn't a sentence end.
  static let abbreviations: Set<String> = ["mr", "mrs", "ms", "dr", "st", "jr", "sr", "inc", "ltd", "co", "vs", "no",
                                           "prof", "approx", "dept", "e.g", "i.e"]

  public init(_ text: String) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.count > CardText.shortLimit, !text.contains(where: \.isNewline) else {
      self.init(headline: nil, details: [])
      return
    }
    var head: String
    var rest: String
    if let dash = text.range(of: " — ") ?? text.range(of: " – ") {
      head = String(text[..<dash.lowerBound])
      rest = String(text[dash.upperBound...])
    } else {
      let sentences = Self.sentences(text)
      guard sentences.count > 1 else {
        self.init(headline: nil, details: [])
        return
      }
      head = sentences[0]
      rest = sentences.dropFirst().joined(separator: " ")
    }
    head = Self.trimmedEnds(head)
    guard !head.isEmpty, head.count <= Self.headlineLimit else {
      self.init(headline: nil, details: [])
      return
    }
    let details = Self.sentences(rest)
      .flatMap { $0.components(separatedBy: "; ") }
      .map(Self.trimmedEnds)
      .filter { !$0.isEmpty }
    self.init(headline: head, details: details)
  }

  init(headline: String?, details: [String]) {
    self.headline = headline
    self.details = details
  }

  /// Splits at ". " (also "! ", "? ") followed by an uppercase letter, unless the word before is an initial or an
  /// abbreviation. Each sentence keeps its own punctuation.
  static func sentences(_ text: String) -> [String] {
    var sentences: [String] = []
    var start = text.startIndex
    var index = text.startIndex
    while index < text.endIndex {
      let char = text[index]
      let next = text.index(after: index)
      if ".!?".contains(char), next < text.endIndex, text[next] == " " {
        let after = text.index(after: next)
        let word = text[start..<index].split(separator: " ").last.map { $0.lowercased() } ?? ""
        let isAbbreviation = char == "." && (word.count == 1 || abbreviations.contains(word))
        if after < text.endIndex, text[after].isUppercase, !isAbbreviation {
          sentences.append(String(text[start...index]))
          start = after
          index = after
          continue
        }
      }
      index = next
    }
    sentences.append(String(text[start...]))
    return sentences.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  /// Punctuation that can't open or close a line on its own: a list dash, a dangling comma or colon, a separator.
  static let strayPunctuation = Set(",;:-–—")

  /// Trims spaces and stray punctuation at both ends ("- runs the rota,", "Projects:" with its list split off, a lone
  /// "-"); the writer's full stops, ellipses and inner punctuation stay.
  static func trimmedEnds(_ text: String) -> String {
    var text = Substring(text)
    while let first = text.first, first.isWhitespace || strayPunctuation.contains(first) { text.removeFirst() }
    while let last = text.last, last.isWhitespace || strayPunctuation.contains(last) { text.removeLast() }
    return String(text)
  }

  /// A line as drawn: its first letter uppercased and a closing full stop when it has none, so every line of a
  /// shaped description reads as one sentence, an item split off mid-sentence ("also mentors…") included
  /// (design-critic 2026-12-29). A first word with a capital inside ("iOS", "eBay") is left as written. Display only:
  /// the stored text, copy and VoiceOver keep the writer's text.
  public static func displayed(_ line: String) -> String {
    var line = line
    if let first = line.first, first.isLowercase,
       !line.prefix(while: { !$0.isWhitespace }).contains(where: \.isUppercase) {
      line = first.uppercased() + line.dropFirst()
    }
    if let last = line.last, !".!?…:".contains(last) { line += "." }
    return line
  }
}

/// A person description on the card face (spec 063). Laid out from `PersonDescription`: a headline
/// over its detail lines, centred, each line balanced. A description with no shape falls back to `EvenText` in the
/// given font and alignment (spec 042), as before.
public struct PersonDescriptionText: View {
  let text: String
  let isQuestion: Bool
  let font: CardFont
  let alignment: TextAlignment

  /// `font` is the paragraph font (the prompt tier or `.body`); `isQuestion` picks the prompt sizes.
  public init(_ text: String, isQuestion: Bool, font: CardFont, alignment: TextAlignment) {
    self.text = text
    self.isQuestion = isQuestion
    self.font = font
    self.alignment = alignment
  }

  /// Headline and detail fonts: as the question, the headline takes the long-prompt tier and details the body;
  /// as an answer or caption, a body headline over subheadline details: never heavier than the name above it.
  static func fonts(isQuestion: Bool) -> (headline: CardFont, detail: CardFont) {
    isQuestion ? (.cardFaceSmall, .body) : (.body, .subheadline)
  }

  /// The caption width (photo + `l` each side): detail lines longer than that read as a paragraph again.
  static let measure = Theme.Photo.card + 2 * Theme.Spacing.l

  public var body: some View {
    let shape = PersonDescription(text)
    if let headline = shape.headline {
      let fonts = Self.fonts(isQuestion: isQuestion)
      // Items sit `m` apart, about twice a wrapped line's extra leading, so a wrapped item never reads as two
      // (design-critic 2026-12-29). Detail lines keep the caption measure, so a no-photo card reads as a column too.
      VStack(spacing: Theme.Spacing.m) {
        EvenText(PersonDescription.displayed(headline), font: fonts.headline, alignment: .center)
        ForEach(Array(shape.details.enumerated()), id: \.offset) { _, line in
          EvenText(PersonDescription.displayed(line), font: fonts.detail, alignment: .center)
            .frame(maxWidth: Self.measure)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: text))
    } else {
      EvenText(text, font: font, alignment: alignment)
    }
  }
}
