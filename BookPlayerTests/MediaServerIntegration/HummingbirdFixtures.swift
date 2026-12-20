//
//  HummingbirdFixtures.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import Foundation

/// NNELS accounts on the built-in Hummingbird server, and what the Hummingbird tests check requests
/// against (fork)
enum HummingbirdFixtures {
  /// An NNELS account saved the way sign-in saves one today
  static func account(id: String, userName: String, password: String) -> HummingbirdConnectionData {
    HummingbirdConnectionData(
      id: id,
      url: HummingbirdServer.url,
      serverName: HummingbirdServer.libraryName,
      userName: userName,
      password: password
    )
  }

  /// Where the July builds keep which connection is active, as `IntegrationConnectionStore` reads it
  static let activeConnectionDefaultsKey = "hummingbird_active_connection_id"

  /// Saves `accounts` the way a launch finds them: in the Keychain, with `active` chosen
  static func save(
    _ accounts: [HummingbirdConnectionData],
    active: String?,
    keychain: KeychainServiceMock,
    defaults: UserDefaults
  ) throws {
    if !accounts.isEmpty {
      try keychain.set(accounts, key: .hummingbirdConnection)
    }
    if let active {
      defaults.set(active, forKey: activeConnectionDefaultsKey)
    }
  }

  /// The built-in server's address for a path under it
  static func onTheServer(_ path: String) -> String {
    HummingbirdServer.url.appendingPathComponent(path).absoluteString
  }

  /// The Authorization header every authenticated request carries
  static func basic(_ user: String, _ password: String) -> String {
    "Basic " + Data("\(user):\(password)".utf8).base64EncodedString()
  }
}
