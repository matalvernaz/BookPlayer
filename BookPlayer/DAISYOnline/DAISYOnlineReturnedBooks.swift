//
//  DAISYOnlineReturnedBooks.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Books given back while the app runs (fork), kept off the bookshelf while the library goes on listing
/// them: a library can answer from a list it read before the return (the live run of 2026-12-20 showed a
/// returned book still on the bookshelf, though not whose list it was). A book is forgotten once a list
/// from the library leaves it out, or when the reader borrows it again, so a book that's really on loan
/// again always shows.
@MainActor
final class DAISYOnlineReturnedBooks: BPLogger {
  /// Content ids, by account id
  private var bookIDs: [String: Set<String>] = [:]

  func record(accountID: String, bookID: String) {
    bookIDs[accountID, default: []].insert(bookID)
  }

  /// The reader borrowed it again: it's on the bookshelf for real
  func forget(accountID: String, bookID: String) {
    bookIDs[accountID]?.remove(bookID)
  }

  /// The bookshelf of `accountID` as the library listed it, without the books given back here. A book
  /// given back that the list leaves out is forgotten: the library has caught up
  func shelf(_ books: [DAISYOnlineBookRef], accountID: String) -> [DAISYOnlineBookRef] {
    let stillListed = (bookIDs[accountID] ?? []).intersection(books.map(\.id))
    bookIDs[accountID] = stillListed
    if !stillListed.isEmpty {
      // Says whether libraries do this at all, without naming a book
      Self.logger.info("DAISY Online: the library still lists \(stillListed.count) book(s) given back here, left off the bookshelf")
    }
    return books.filter { !stillListed.contains($0.id) }
  }
}
