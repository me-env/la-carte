import Dependencies
import DependenciesMacros
import UIKit
import UniformTypeIdentifiers

/// Hands a card to the user's AI app (spec 016): copies its text, then opens the app picked in Settings.
@DependencyClient
public struct AskAIClient: Sendable {
  public var copy: @Sendable (_ text: String) -> Void
  /// A token (spec 033b decision 5): gone from this iPhone after 2 minutes, kept out of clipboard history, but still
  /// handed to the Mac by Universal Clipboard (so not `.localOnly`).
  public var copySecret: @Sendable (_ text: String) -> Void
  /// False when no installed app claims the universal link.
  public var open: @Sendable (_ url: URL) async -> Bool = { _ in false }
}

extension AskAIClient: DependencyKey {
  public static let liveValue = AskAIClient(
    copy: { UIPasteboard.general.string = $0 },
    copySecret: { text in
      UIPasteboard.general.setItems(
        [
          [
            UTType.utf8PlainText.identifier: text,
            "org.nspasteboard.ConcealedType": Data(),
            "org.nspasteboard.TransientType": Data(),
          ]
        ],
        options: [.expirationDate: Date.now.addingTimeInterval(120)]
      )
    },
    open: { @MainActor url in await UIApplication.shared.open(url, options: [.universalLinksOnly: true]) }
  )
  public static let previewValue = AskAIClient(copy: { _ in }, copySecret: { _ in }, open: { _ in false })
  public static let testValue = AskAIClient()
}

extension DependencyValues {
  public var askAI: AskAIClient {
    get { self[AskAIClient.self] }
    set { self[AskAIClient.self] = newValue }
  }
}
