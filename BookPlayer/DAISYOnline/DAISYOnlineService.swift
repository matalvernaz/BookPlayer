//
//  DAISYOnlineService.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// The DAISY Online accounts and their sessions (fork). An account is saved only once its library has
/// taken the name and password; each account keeps one client, so its session and cookie are shared by
/// every screen that talks to that library.
@MainActor
@Observable
final class DAISYOnlineService {
  /// Where the accounts are kept
  let accounts: DAISYOnlineAccounts

  private nonisolated let readingSystem: DODPReadingSystemAttributes
  private nonisolated let makeTransport: @Sendable () -> DODPTransport
  /// One client per saved account, by account id, made when first needed
  @ObservationIgnored private var clients: [String: DODPClient] = [:]

  /// `nonisolated` because the environment's placeholder is made outside any actor
  nonisolated init(
    accounts: DAISYOnlineAccounts = DAISYOnlineAccounts(),
    readingSystem: DODPReadingSystemAttributes = .current(),
    makeTransport: @escaping @Sendable () -> DODPTransport = { DODPSessionTransport() }
  ) {
    self.accounts = accounts
    self.readingSystem = readingSystem
    self.makeTransport = makeTransport
  }

  /// Reads the saved accounts
  func setup() {
    accounts.reload()
  }

  /// Signs in to a library and, once it has taken the name and password, saves the account and makes it
  /// the active one. Nothing is saved when it fails. `replacingID` is the account being signed in again,
  /// whose old session is ended
  @discardableResult
  func signIn(
    to library: DAISYOnlineLibrary,
    userName: String,
    password: String,
    replacingID: String? = nil
  ) async throws -> DAISYOnlineConnectionData {
    let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
    let client = try makeClient(url: library.serviceURL, userName: name, password: password)
    try await client.signIn()
    // The sign-in screen closed while the library answered: nobody is waiting for this account
    try Task.checkCancellation()

    let saved = accounts.save(
      url: library.serviceURL,
      serverName: library.name,
      userName: name,
      password: password,
      replacingID: replacingID
    )
    let previous = [saved.id, replacingID].compactMap { $0 }.compactMap { clients.removeValue(forKey: $0) }
    clients[saved.id] = client
    for old in previous {
      await old.retire()
    }
    return saved
  }

  /// The client for a saved account: the one already talking to its library, else a new one, which
  /// signs in on its first call
  func client(for account: DAISYOnlineConnectionData) throws -> DODPClient {
    if let client = clients[account.id] {
      return client
    }
    let client = try makeClient(url: account.url, userName: account.userName, password: account.password)
    clients[account.id] = client
    return client
  }

  /// The client for the saved account with `id`; nil when there's no such account anymore
  func client(forAccountID id: String) throws -> DODPClient? {
    guard let account = accounts.connections.first(where: { $0.id == id }) else {
      return nil
    }
    return try client(for: account)
  }

  /// Forgets an account and ends its session. Its client is retired, so a download still holding it
  /// stops instead of signing in again
  func remove(id: String) async {
    accounts.remove(id: id)
    if let client = clients.removeValue(forKey: id) {
      await client.retire()
    }
  }

  private func makeClient(url: URL, userName: String, password: String) throws -> DODPClient {
    try DODPClient(
      account: .init(serviceURL: url, username: userName, password: password),
      readingSystem: readingSystem,
      transport: makeTransport()
    )
  }
}
