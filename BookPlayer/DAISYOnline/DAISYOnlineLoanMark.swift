//
//  DAISYOnlineLoanMark.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Which DAISY Online loan a book in the library came from (fork). The import writes it into the book's
/// `.daisy` folder before the book moves into the library, so it goes wherever the book is moved. A
/// returned book's library copies are found by it, never by a remembered path alone: an older build can
/// move a book without updating where it's remembered, and another book can take the old path.
struct DAISYOnlineLoanMark: Codable, Equatable {
  static let fileName = "loan.json"

  /// The DAISY Online account's id (`DAISYOnlineConnectionData.id`)
  let accountID: String
  /// The book's content id on the reader's bookshelf
  let contentID: String

  init(accountID: String, contentID: String) {
    self.accountID = accountID
    self.contentID = contentID
  }

  /// The mark of a DAISY Online download; nil for any other server's
  init?(source: MediaServerSourceInfo) {
    guard source.kind == .daisyOnline else {
      return nil
    }
    self.init(accountID: source.connectionId, contentID: source.itemId)
  }

  /// The download's provenance, as the library keeps it
  var source: MediaServerSourceInfo {
    MediaServerSourceInfo(kind: .daisyOnline, connectionId: accountID, itemId: contentID)
  }

  static func load(fromBookFolder folder: URL) -> DAISYOnlineLoanMark? {
    DAISYBookFolderFile.read(DAISYOnlineLoanMark.self, named: fileName, fromBookFolder: folder)
  }

  func write(toBookFolder folder: URL, fileManager: FileManager = .default) throws {
    try DAISYBookFolderFile.write(self, named: Self.fileName, toBookFolder: folder, fileManager: fileManager)
  }
}
