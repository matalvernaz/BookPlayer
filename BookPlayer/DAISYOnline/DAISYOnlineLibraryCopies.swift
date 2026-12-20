//
//  DAISYOnlineLibraryCopies.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// A DAISY Online loan's copies in the library (fork): every book folder whose loan mark names it,
/// wherever the reader has moved it. Found by the mark, never by a remembered path: an older build moves
/// a book without telling the provenance store, and another book can take the old path.
@MainActor
struct DAISYOnlineLibraryCopies {
  /// The library's own folder, where imported books live
  let libraryFolder: URL
  let libraryService: LibraryServiceProtocol
  let remover: LibraryItemRemover

  /// The paths, relative to the library folder, of the book folders marked with `mark`. Walked off the
  /// main actor: a big library has thousands of folders
  func paths(of mark: DAISYOnlineLoanMark) async -> [String] {
    let libraryFolder = libraryFolder
    return await Task.detached(priority: .userInitiated) {
      Self.walk(libraryFolder, for: mark)
    }.value
  }

  private nonisolated static func walk(_ libraryFolder: URL, for mark: DAISYOnlineLoanMark) -> [String] {
    guard let walk = FileManager.default.enumerator(atPath: libraryFolder.path) else {
      return []
    }
    var found = [String]()
    while let path = walk.nextObject() as? String {
      guard walk.fileAttributes?[.type] as? FileAttributeType == .typeDirectory else {
        continue
      }
      // A book's own files, never a copy. Other folders whose names start with a dot are the reader's
      // own: the library lets them name a folder ".Reading"
      guard (path as NSString).lastPathComponent != DAISYNavigation.directoryName else {
        walk.skipDescendants()
        continue
      }
      guard DAISYOnlineLoanMark.load(fromBookFolder: libraryFolder.appendingPathComponent(path, isDirectory: true)) == mark else {
        continue
      }
      found.append(path)
      // A DAISY book holds no other book
      walk.skipDescendants()
    }
    return found
  }

  /// A folder found as a copy no longer carries the loan's mark: something else is at its path now
  struct NoLongerACopy: Error {}

  /// Takes the copies of `mark` at `paths` out: through the library, as the reader's own Delete does, or
  /// for a folder the library doesn't list (an import cut short), the folder alone. Each one's mark is
  /// read again first, since the walk ran off the main actor and the library can have changed since.
  /// Stops at the first one that can't go, and throws why
  func remove(_ paths: [String], markedWith mark: DAISYOnlineLoanMark) throws {
    for path in paths {
      let folder = libraryFolder.appendingPathComponent(path, isDirectory: true)
      guard DAISYOnlineLoanMark.load(fromBookFolder: folder) == mark else {
        throw NoLongerACopy()
      }
      if let item = libraryService.getSimpleItem(with: path) {
        try remover.remove([item], mode: .deep)
      } else {
        try FileManager.default.removeItem(at: folder)
      }
    }
  }
}
