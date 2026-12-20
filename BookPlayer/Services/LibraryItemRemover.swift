//
//  LibraryItemRemover.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Takes items out of the library the way the user's own Delete does (fork): the player stops first when
/// it's playing one of them, then the delete, the parent folder's details, and the delete sent to sync.
/// Shared by the library's Delete, the Hummingbird loan-expiry scanner and a DAISY Online return, so a
/// fix reaches all three. It tells no media server anything: whoever deletes decides that.
@MainActor
struct LibraryItemRemover {
  let libraryService: LibraryServiceProtocol
  let playerManager: PlayerManagerProtocol
  let syncService: SyncServiceProtocol

  /// Throws what the delete threw; nothing after it runs then
  func remove(_ items: [SimpleLibraryItem], mode: DeleteMode) throws {
    if mode == .deep,
       items.contains(where: { $0.relativePath == playerManager.currentItem?.relativePath }) {
      playerManager.stop()
    }

    let parentFolder = items.first?.parentFolder
    try libraryService.delete(items, mode: mode)

    if let parentFolder {
      libraryService.rebuildFolderDetails(parentFolder)
    }
    syncService.scheduleDelete(items, mode: mode)
  }
}
