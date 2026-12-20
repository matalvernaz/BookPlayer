//
//  IntegrationKind.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// The kinds of server Media Servers lists. Declaration order is the order its Add menu offers them
/// and its list groups their accounts in.
enum IntegrationKind: String, Identifiable, CaseIterable {
  case jellyfin
  case audiobookshelf
  /// Fork: NNELS, through the built-in Hummingbird server (`HummingbirdServer`)
  case hummingbird
  /// Fork
  case soundbooth
  /// Fork: DAISY Online libraries such as CELA
  case daisyOnline
  var id: String { rawValue }

  /// The service's own name, never translated
  var displayName: String {
    switch self {
    case .jellyfin: return "Jellyfin"
    case .audiobookshelf: return "Audiobookshelf"
    case .hummingbird: return HummingbirdServer.libraryName
    case .soundbooth: return "SoundBooth"
    case .daisyOnline: return DAISYOnlineLibrary.serviceName
    }
  }

  /// One line under the name in the Add menu, saying what the service brings in
  var addMenuSummary: String {
    switch self {
    case .jellyfin: return "integration_jellyfin_summary".localized
    case .audiobookshelf: return "integration_audiobookshelf_summary".localized
    case .hummingbird: return "integration_hummingbird_summary".localized
    case .soundbooth: return "integration_soundbooth_summary".localized
    case .daisyOnline: return "integration_daisy_online_summary".localized
    }
  }
}
