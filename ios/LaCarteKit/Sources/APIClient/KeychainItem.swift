import Dependencies
import Foundation
import Security

/// One secret of the app, a Keychain generic password of service `la-carte` (spec 003): secrets never go to
/// `UserDefaults`. A struct of closures so tests swap the Keychain for memory.
public struct KeychainItem: Sendable {
  var load: @Sendable () -> String?
  /// `nil` deletes the item.
  var save: @Sendable (_ value: String?) -> Void

  /// The owner's token from before accounts (now a PAT), shared with the widget (spec 007). Deleted on sign-in and
  /// sign-out (spec 030c decision 5).
  static let apiToken = keychain(account: "api-token", accessGroup: AppGroup.id)
  /// The widget's own `stats` token, `WidgetToken` JSON, shared with the widget (spec 030c decision 6).
  static let widgetToken = keychain(account: "widget-token", accessGroup: AppGroup.id)
  /// The sign-in `Session` JSON: the app's default access group, so the widget never sees it (spec 030c decision 3).
  static let session = keychain(account: "session", accessGroup: nil)

  static func keychain(account: String, accessGroup: String?) -> KeychainItem {
    /// Built per call: CF dictionaries aren't `Sendable`.
    @Sendable func query() -> [CFString: Any] {
      var item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
      ]
      item[kSecAttrAccessGroup] = accessGroup
      return item
    }
    return KeychainItem(
      load: {
        var query = query()
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
          let data = result as? Data
        else { return nil }
        return String(decoding: data, as: UTF8.self)
      },
      save: { value in
        SecItemDelete(query() as CFDictionary)
        guard let value else { return }
        var item = query()
        item[kSecValueData] = Data(value.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
      }
    )
  }

  /// An item held in memory: previews and tests.
  static func inMemory(_ value: String? = nil) -> KeychainItem {
    let value = LockIsolated(value)
    return KeychainItem(load: { value.value }, save: { value.setValue($0) })
  }

  /// Moves the token saved before spec 007 (default access group) into the App Group's access group, once.
  /// Does nothing when the shared item already exists, so running it again is harmless.
  public static func migrateAPITokenToSharedGroup() {
    guard let group = AppGroup.id, apiToken.load() == nil else { return }
    let shared: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "api-token",
      kSecAttrAccessGroup: group,
    ]
    var legacy = shared
    legacy[kSecAttrAccessGroup] = nil  // matches the legacy item only: the shared one doesn't exist
    moveLegacyItem(
      update: { SecItemUpdate(legacy as CFDictionary, [kSecAttrAccessGroup: group] as CFDictionary) },
      copy: {
        var query = legacy
        query[kSecReturnData] = true
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
          let attributes = result as? [CFString: Any],
          let data = attributes[kSecValueData] as? Data,
          let legacyGroup = attributes[kSecAttrAccessGroup] as? String
        else { return nil }
        return (data, legacyGroup)
      },
      add: { data in
        var item = shared
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil)
      },
      delete: { legacyGroup in
        var item = legacy
        item[kSecAttrAccessGroup] = legacyGroup
        SecItemDelete(item as CFDictionary)
      }
    )
  }

  /// Tries the atomic in-place move first; if the Keychain refuses it, copies the item and deletes the legacy one
  /// only once the copy is stored, so a failure never loses the token.
  static func moveLegacyItem(
    update: () -> OSStatus,
    copy: () -> (data: Data, accessGroup: String)?,
    add: (Data) -> OSStatus,
    delete: (String) -> Void
  ) {
    let updated = update()
    guard updated != errSecSuccess, updated != errSecItemNotFound, let legacy = copy() else { return }
    if add(legacy.data) == errSecSuccess {
      delete(legacy.accessGroup)
    }
  }
}

private let service = "la-carte"
