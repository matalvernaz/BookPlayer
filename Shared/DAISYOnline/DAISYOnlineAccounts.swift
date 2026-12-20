//
//  DAISYOnlineAccounts.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The DAISY Online accounts saved on this device (fork), kept in the Keychain by the store Jellyfin,
/// Audiobookshelf and Hummingbird share. Persistence only: signing in and talking to a library are the
/// app's (`DAISYOnlineService`).
@MainActor
@Observable
public final class DAISYOnlineAccounts {
  /// `nonisolated` so the `nonisolated init` can read it
  private nonisolated static let activeConnectionIDKey = "daisy_online_active_connection_id"

  private let store: IntegrationConnectionStore<DAISYOnlineConnectionData>

  public var connections: [DAISYOnlineConnectionData] { store.connections }
  /// The account the library screen opens, the first one when none was picked
  public var active: DAISYOnlineConnectionData? { store.active }

  /// `nonisolated` because the app's service is built as an environment placeholder outside any actor
  public nonisolated init(keychainService: KeychainServiceProtocol = KeychainService(), defaults: UserDefaults = .standard) {
    self.store = IntegrationConnectionStore(
      keychainKey: .daisyOnlineConnection,
      activeIDDefaultsKey: Self.activeConnectionIDKey,
      keychain: keychainService,
      defaults: defaults
    )
  }

  /// Reads the saved accounts from the Keychain
  public func reload() {
    store.reload()
  }

  /// Saves an account a sign-in has just proved and makes it the active one. The same name at the same
  /// address, or the account the sign-in started from (`replacingID`), is updated rather than added again.
  @discardableResult
  public func save(
    url: URL,
    serverName: String,
    userName: String,
    password: String,
    replacingID: String? = nil
  ) -> DAISYOnlineConnectionData {
    store.upsert(url: url, userID: userName, replacingID: replacingID) { replaced in
      DAISYOnlineConnectionData(
        id: replaced?.id ?? UUID().uuidString,
        url: url,
        serverName: serverName,
        userName: userName,
        password: password
      )
    }.saved
  }

  /// Makes `id` the account the library screen opens; false when there's no such account
  @discardableResult
  public func activate(id: String) -> Bool {
    store.setActive(id: id)
  }

  /// Forgets an account, returning it so the caller can end its session
  @discardableResult
  public func remove(id: String) -> DAISYOnlineConnectionData? {
    store.remove(id: id)
  }
}
