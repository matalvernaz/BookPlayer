//
//  DAISYLandingCompleter.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Finishes DAISY book landings an earlier launch didn't (fork). The import moves a finished book folder
/// into the library folder, then the library inserts it, binds it and titles its files; if the app dies in
/// between, the folder is there with a landing journal that isn't complete (`DAISYLandingJournal`). This
/// finds those folders and does what's missing: removes the file the book came from if the import was done
/// with it, registers the rows, binds and orders, then marks the journal complete. Each step is safe to
/// repeat.
///
/// It runs once, at launch, and only ever touches landings an earlier launch left (each journal says which
/// launch wrote it). An import of this launch may be landing books at the same time, and finishing those
/// here would put them in the library twice, once from here and once from the import's own insert.
@MainActor
final class DAISYLandingCompleter: BPLogger {
  private let libraryService: LibraryService
  private let syncService: SyncServiceProtocol

  init(libraryService: LibraryService, syncService: SyncServiceProtocol) {
    self.libraryService = libraryService
    self.syncService = syncService
  }

  /// Landings are only ever at the top of the library folder: the import moves books there, and one that
  /// was moved elsewhere afterwards had its rows, so its landing was done
  /// - Parameter currentSession: this launch (tests pass another, to stand for a later launch)
  func sweep(currentSession: UUID = DAISYLandingJournal.currentSession) async {
    let processedFolder = DataManager.getProcessedFolderURL()
    let entries = (try? FileManager.default.contentsOfDirectory(
      at: processedFolder,
      includingPropertiesForKeys: [.isDirectoryKey],
      options: [.skipsHiddenFiles]
    )) ?? []

    for folder in entries where DAISYLandingJournal.needsFinishing(bookFolder: folder, currentSession: currentSession) {
      await finish(folder)
    }
  }

  private func finish(_ folder: URL) async {
    guard var journal = DAISYLandingJournal.load(fromBookFolder: folder) else { return }

    // The source first, when the import was done with it: the book is all here (it moved in whole), and
    // a source left behind would be offered for import again. One the import wasn't done with is kept
    // (another book in it, or other files, hadn't come in); importing it again skips this book. So is a
    // file put at its path since, under the same name: it's not the one the book came from.
    if let source = journal.source, journal.releasesSource {
      let sourceURL = source.url(
        documentsFolder: DataManager.getDocumentsFolderURL(),
        sharedFilesFolder: DataManager.getSharedFilesFolderURL()
      )
      if journal.sourceFingerprint?.matches(sourceURL) == true {
        try? FileManager.default.removeItem(at: sourceURL)
      }
    }

    guard let item = await libraryService.finishDAISYLanding(at: folder) else {
      Self.logger.warning("DAISY landing not finished, not in the library folder: \(folder.lastPathComponent)")
      return
    }

    journal.isComplete = true
    try? journal.write(toBookFolder: folder)

    // Its rows were never sent: the import that would have sent them didn't get that far
    await syncService.scheduleUpload(items: [item])
    Self.logger.info("DAISY landing finished: \(item.relativePath)")
  }
}
