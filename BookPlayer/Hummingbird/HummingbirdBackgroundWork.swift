//
//  HummingbirdBackgroundWork.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// What Hummingbird books need while the app runs (fork): returning a deleted book, returning and
/// deleting books whose loan ran out, sending positions back and pulling bookmarks saved elsewhere.
/// `MainCoordinator` keeps it for the app's life.
@MainActor
final class HummingbirdBackgroundWork {
  /// Returns a Hummingbird book when the user deletes it
  private let loanReturns: HummingbirdLoanReturns
  /// Returns and deletes Hummingbird books whose loan ran out
  private let loanExpiryScanner: HummingbirdLoanExpiryScanner
  /// Sends Hummingbird books' positions back to their servers
  private let progressReporter: HummingbirdProgressReporter
  /// Starts unplayed Hummingbird books at their server bookmark
  private let bookmarkPuller: HummingbirdBookmarkPuller

  init(
    connectionService: HummingbirdConnectionService,
    sourceStore: MediaServerSourceStore,
    libraryService: LibraryService,
    playerManager: PlayerManager,
    syncService: SyncService
  ) {
    self.loanReturns = HummingbirdLoanReturns(connectionService: connectionService)
    self.loanExpiryScanner = HummingbirdLoanExpiryScanner(
      connectionService: connectionService,
      sourceStore: sourceStore,
      libraryService: libraryService,
      playerManager: playerManager,
      syncService: syncService
    )
    self.progressReporter = HummingbirdProgressReporter(
      playerManager: playerManager,
      sourceStore: sourceStore
    ) { [connectionService] bookmark, bookId, connectionId in
      try await connectionService.reportBookmark(bookmark, bookId: bookId, connectionId: connectionId)
    }
    self.bookmarkPuller = HummingbirdBookmarkPuller(
      sourceStore: sourceStore,
      libraryService: libraryService,
      isLoadedInPlayer: { [playerManager] relativePath in
        playerManager.currentItem?.relativePath == relativePath
      }
    ) { [connectionService] bookId, connectionId in
      try await connectionService.fetchBookmark(bookId: bookId, connectionId: connectionId)
    }
  }

  /// Once the app is up
  func start() {
    // Loans that ran out while the app was closed; coming back to the foreground scans again
    Task { await loanExpiryScanner.scan() }
    // Bookmarks saved elsewhere for Hummingbird books not played here yet
    bookmarkPuller.startPull()
  }
}
