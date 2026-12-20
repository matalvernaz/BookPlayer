//
//  DAISYOnlineBookRef.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// One book a DAISY Online list names (fork): on the bookshelf, or found by a search
struct DAISYOnlineBookRef: Hashable, Identifiable, Sendable {
  let id: String
  /// The list's words for it, usually the title; its id when the list gave none
  let title: String
  /// Lent but not issued yet: on the library's "new" list. Issued when it's downloaded
  let isNew: Bool
  /// On the reader's bookshelf, so it can be downloaded. A search result has to be borrowed first
  let isOnShelf: Bool

  init(item: DODPContentItem, isNew: Bool, isOnShelf: Bool) {
    self.id = item.id
    self.title = item.label?.text ?? item.id
    self.isNew = isNew
    self.isOnShelf = isOnShelf
  }
}
