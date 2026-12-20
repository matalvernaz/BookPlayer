//
//  DAISYOnlineConnectionData.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// One saved DAISY Online account (fork): a library's service address, the reader's name and password.
/// A DAISY Online session starts with the password (logOn) and the library ends it when it likes, so
/// the password is kept, in the Keychain, to start the next one.
public struct DAISYOnlineConnectionData: Codable, Identifiable, Equatable, Sendable {
  public let id: String
  /// The library's DAISY Online service address, always https
  public let url: URL
  /// What the app calls the library: a known library's name ("CELA"), else its address's host
  public let serverName: String
  public let userName: String
  public let password: String

  public init(id: String = UUID().uuidString, url: URL, serverName: String, userName: String, password: String) {
    self.id = id
    self.url = url
    self.serverName = serverName
    self.userName = userName
    self.password = password
  }
}

extension DAISYOnlineConnectionData: IntegrationConnectionPayload {
  /// A library account is named, not numbered: the name is the identity
  var userID: String { userName }
  /// What signs the account in: the name and the password, as Hummingbird's. Not the password alone:
  /// the store drops a record with an empty token at launch, and a library that took an empty password
  /// at sign-in takes it at every logOn after
  var token: String { "\(userName):\(password)" }
  /// A DAISY Online service is one library. Computed, so nothing is stored for it
  var selectedLibraryId: String? {
    get { nil }
    set {}
  }
  /// DAISY Online calls carry no headers of the user's. Computed, so nothing is stored for it
  var customHeaders: [String: String] {
    get { [:] }
    set {}
  }
}

extension DAISYOnlineConnectionData: CustomDebugStringConvertible {
  public var debugDescription: String {
    "DAISYOnlineConnectionData(\(url), \(serverName), \(userName), password <redacted>)"
  }
}
