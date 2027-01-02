import Foundation
import Testing

import APIClient

/// Spec 067 decision 3: which failures mean the phone has no usable network.
struct NoConnectionTests {
  @Test(arguments: [
    URLError.Code.notConnectedToInternet, .networkConnectionLost, .timedOut, .dataNotAllowed, .internationalRoamingOff,
    .cannotFindHost, .dnsLookupFailed,
  ])
  func aMissingNetwork(code: URLError.Code) {
    #expect(code.isNoConnection)
  }

  @Test(arguments: [URLError.Code.cannotConnectToHost, .cannotDecodeContentData, .badServerResponse, .cancelled])
  func anythingElse(code: URLError.Code) {
    #expect(!code.isNoConnection)
  }
}
