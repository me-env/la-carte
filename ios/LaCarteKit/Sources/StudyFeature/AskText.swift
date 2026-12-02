import APIClient

/// The card written out for an AI app (spec 016): its id, so an agent can look it up, and both sides as shown.
enum AskText {
  static func make(for card: Card) -> String {
    guard card.type != .station else {
      // A station card has no answer fields: the server's plain-text sides say it (spec 039 decision 9).
      return "This is the card \(card.id.uuidString.lowercased()) in the Alfred la Carte flashcard app.\n"
        + "Question: \(card.front)\nAnswer: \(card.back)\n\n"
    }
    let answer = card.type == .person ? card.type.fields.filter { !card.prompt.contains($0) } : card.answer
    return "This is the card \(card.id.uuidString.lowercased()) in the Alfred la Carte flashcard app.\n"
      + "Question: \(side(card.prompt, of: card))\nAnswer: \(side(answer, of: card))\n\n"
  }

  /// Basic fields as bare text; person fields as `Label: value`, since a lone "Ada" doesn't say what it is.
  private static func side(_ names: [String], of card: Card) -> String {
    card.type.fields
      .filter { names.contains($0) && card.fields[$0]?.isEmpty == false }
      .map { name in
        let value = card.fields[name] ?? ""
        return card.type == .person ? "\(name.prefix(1).uppercased() + name.dropFirst()): \(value)" : value
      }
      .joined(separator: "; ")
  }
}
