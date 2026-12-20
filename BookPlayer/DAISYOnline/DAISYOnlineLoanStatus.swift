//
//  DAISYOnlineLoanStatus.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Where a book stands with its library, asked before it's returned (fork). DODP refuses a return of a
/// book that isn't issued to the reader, or of one the library doesn't take back (5.2.3), so neither is
/// ever sent.
enum DAISYOnlineLoanStatus: Equatable {
  /// Issued to the reader and to be given back. `title` is the library's, for telling the reader
  case onLoan(title: String)
  /// Issued, but the library doesn't take it back: it leaves the bookshelf when the library says
  case kept
  /// Not on the bookshelf anymore: given back some other way, or its loan ran out
  case notIssued

  /// The library handed over only part of the bookshelf, and the book wasn't in that part: whether it's
  /// still on loan isn't known, so nothing is deleted
  struct IncompleteBookshelf: Error {}

  /// Asks the library about the book with content id `contentID`
  static func of(_ contentID: String, at client: DODPClient) async throws -> DAISYOnlineLoanStatus {
    let issued = try await client.contentList(DODPContentListID.issued)
    guard issued.items.contains(where: { $0.id == contentID }) else {
      guard issued.items.count >= issued.totalItems else {
        throw IncompleteBookshelf()
      }
      return .notIssued
    }
    let metadata = try await client.metadata(contentID)
    return metadata.requiresReturn ? .onLoan(title: metadata.title) : .kept
  }
}
