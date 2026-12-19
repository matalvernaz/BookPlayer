//
//  DAISYNavigationEntry.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// A heading or page as the navigation file lists it, before its link is followed
struct DAISYNavigationEntry {
  var id: String?
  var level: Int
  var kind: DAISYNavigation.PageKind
  var label: String
  var link: String
  /// The file the link is written in, which it's relative to
  var linkSource: String
}
