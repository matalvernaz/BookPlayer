//
//  DAISYOnlineServices.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// The app's DAISY Online pieces, built together (fork): the accounts and their sessions, the books
/// downloading, and the returns, which need both. `MainCoordinator` keeps them for the app's lifetime.
@MainActor
struct DAISYOnlineServices {
  let service: DAISYOnlineService
  let downloads: DAISYOnlineDownloads
  let loans: DAISYOnlineLoans

  init(coreServices: CoreServices, importManager: ImportManager, sourceStore: MediaServerSourceStore) {
    let service = DAISYOnlineService()
    service.setup()
    let downloads = DAISYOnlineDownloads()
    downloads.setup(importManager: importManager, libraryService: coreServices.libraryService, sourceStore: sourceStore)
    let copies = DAISYOnlineLibraryCopies(
      libraryFolder: DataManager.getProcessedFolderURL(),
      libraryService: coreServices.libraryService,
      remover: LibraryItemRemover(
        libraryService: coreServices.libraryService,
        playerManager: coreServices.playerManager,
        syncService: coreServices.syncService
      )
    )
    self.service = service
    self.downloads = downloads
    self.loans = DAISYOnlineLoans(downloads: downloads, copies: copies) { accountID in
      try service.client(forAccountID: accountID)
    }
  }
}
