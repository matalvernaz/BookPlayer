//
//  IntegrationKind.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The kinds of server Media Servers lists, one section each
enum IntegrationKind: String, Identifiable {
  case jellyfin
  case audiobookshelf
  /// Fork
  case hummingbird
  /// Fork
  case soundbooth
  /// Fork: DAISY Online libraries such as CELA
  case daisyOnline
  var id: String { rawValue }
}
