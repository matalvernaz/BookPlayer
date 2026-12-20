//
//  MediaServerRow.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// One saved connection as a Media Servers row shows it, whatever the integration
struct MediaServerRow: Identifiable {
  let id: String
  let serverName: String
  let serverUrl: String
  let userName: String
  let customHeaders: [String: String]

  init(_ data: JellyfinConnectionData) {
    self.id = data.id
    self.serverName = data.serverName
    self.serverUrl = data.url.absoluteString
    self.userName = data.userName
    self.customHeaders = data.customHeaders
  }

  init(_ data: AudiobookShelfConnectionData) {
    self.id = data.id
    self.serverName = data.serverName
    self.serverUrl = data.url.absoluteString
    self.userName = data.userName
    self.customHeaders = data.customHeaders
  }

  init(_ data: HummingbirdConnectionData) {
    self.id = data.id
    self.serverName = data.serverName
    self.serverUrl = data.url.absoluteString
    self.userName = data.userName
    self.customHeaders = data.customHeaders
  }

  /// A library account: no headers of the user's
  init(_ data: DAISYOnlineConnectionData) {
    self.id = data.id
    self.serverName = data.serverName
    self.serverUrl = data.url.absoluteString
    self.userName = data.userName
    self.customHeaders = [:]
  }

  /// One hosted service: the account's email is what tells two rows apart
  init(_ data: SoundBoothConnectionData) {
    self.id = data.id
    self.serverName = data.serverName
    self.serverUrl = SoundBoothAPIClient.Configuration.production.baseURL.absoluteString
    self.userName = data.userName
    self.customHeaders = [:]
  }
}
