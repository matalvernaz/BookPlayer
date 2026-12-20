//
//  MediaServerAccountRow.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// One connected server or library account in the Media Servers list, with the service it belongs to.
/// The list shows only these, so a service nobody signed in to takes no room on it.
struct MediaServerAccountRow: Identifiable {
  let kind: IntegrationKind
  let server: MediaServerRow

  /// Unique across services, which choose their account ids independently
  var id: String { "\(kind.rawValue)-\(server.id)" }

  /// The line under the server's name: the service, then the account's user when it has one. A server
  /// named after its service (NNELS) isn't named twice: its line is just the user
  var detail: String {
    guard !server.userName.isEmpty else { return kind.displayName }
    guard server.serverName != kind.displayName else { return server.userName }
    return String(format: "integration_account_detail_format".localized, kind.displayName, server.userName)
  }

  /// Every account, grouped by service in `IntegrationKind`'s order, each service's accounts in the
  /// order that service keeps them
  static func list(_ accountsByKind: [IntegrationKind: [MediaServerRow]]) -> [MediaServerAccountRow] {
    IntegrationKind.allCases.flatMap { kind in
      (accountsByKind[kind] ?? []).map { MediaServerAccountRow(kind: kind, server: $0) }
    }
  }
}
