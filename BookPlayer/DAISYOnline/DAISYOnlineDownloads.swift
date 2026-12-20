//
//  DAISYOnlineDownloads.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation
import UIKit

/// The DAISY Online books downloading now (fork). Lives as long as the app, so a download carries on
/// when the library's screens close. A finished book is handed to the import, which lands it in the
/// library like any DAISY book and asks where it goes, and it's added only once the import has ended
/// with it in. Files wait in a folder of their own in Caches until then, so a download that stopped
/// (the app closed, the network gone) carries on from there.
@MainActor
@Observable
final class DAISYOnlineDownloads: BPLogger {
  enum Phase: Equatable {
    case preparing
    /// The library is getting the book ready
    case waitingForLibrary
    /// Fetching file `file` of `total`
    case downloading(file: Int, total: Int)
    /// Downloaded, and with the import, which can't be cancelled from here
    case adding
    /// In the library
    case added
    case failed(String)
  }

  /// Each download's phase, by `key(accountID:bookID:)`
  private(set) var phases: [String: Phase] = [:]

  @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
  private nonisolated let fetcher: DAISYOnlineFileFetching
  private nonisolated let holdingRoot: URL
  /// The wait before asking a library again for a book it hasn't got ready
  private nonisolated let pause: DODPPause
  /// Gives a finished book to the import and waits for it to end. The import owns `ownedRoot` from then
  /// on and removes it, whatever happens
  @ObservationIgnored private var handOff: ((_ bookFolder: URL, _ ownedRoot: URL) async -> ImportOutcome)?

  /// `nonisolated` because the environment's placeholder is made outside any actor
  nonisolated init(
    fetcher: DAISYOnlineFileFetching = DAISYOnlineURLSessionFetcher(),
    holdingRoot: URL = DAISYOnlineDownloads.defaultHoldingRoot,
    pause: @escaping DODPPause = DODPPauses.real
  ) {
    self.fetcher = fetcher
    self.holdingRoot = holdingRoot
    self.pause = pause
  }

  /// Where finished books go: an import of the book's folder that removes its holding folder after
  func setup(importManager: ImportManager, libraryService: LibraryServiceProtocol) {
    handOff = { bookFolder, ownedRoot in
      let operation = ImportOperation(files: [bookFolder], libraryService: libraryService, ownedSourceRoot: ownedRoot)
      return await ImportOutcome.of(operation) {
        importManager.operationPublisher.send(operation)
      }
    }
  }

  /// Tests stand in for the import
  func setup(handOff: @escaping (_ bookFolder: URL, _ ownedRoot: URL) async -> ImportOutcome) {
    self.handOff = handOff
  }

  nonisolated static var defaultHoldingRoot: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DAISYOnline", isDirectory: true)
  }

  static func key(accountID: String, bookID: String) -> String {
    "\(accountID)/\(bookID)"
  }

  func phase(accountID: String, bookID: String) -> Phase? {
    phases[Self.key(accountID: accountID, bookID: bookID)]
  }

  /// Starts downloading `book`, unless it's downloading already. `title` names the book's folder
  func start(_ book: DAISYOnlineBookRef, title: String, accountID: String, client: DODPClient) {
    let key = Self.key(accountID: accountID, bookID: book.id)
    guard tasks[key] == nil else {
      return
    }
    phases[key] = .preparing
    let holding = holdingFolder(for: key)
    let bookFolder = holding.appendingPathComponent(
      MediaServerDownloadFolders.folderName(title: title, fallback: book.id),
      isDirectory: true
    )
    let download = DAISYOnlineBookDownload(client: client, fetcher: fetcher, pause: pause)
    tasks[key] = Task { [weak self] in
      await self?.run(download, book: book, key: key, bookFolder: bookFolder, holding: holding)
    }
  }

  /// Where a book's files wait until each is whole: beside the book's folder, in the holding folder the
  /// import removes. A title never starts with a dot (`MediaServerFileNames.sanitize`), so never meets it
  private static func stagingFolder(in holding: URL) -> URL {
    holding.appendingPathComponent(stagingFolderName, isDirectory: true)
  }

  private static let stagingFolderName = ".staging"

  /// Waits for a book's download to end, however it ends
  func finished(accountID: String, bookID: String) async {
    await tasks[Self.key(accountID: accountID, bookID: bookID)]?.value
  }

  func cancel(accountID: String, bookID: String) {
    let key = Self.key(accountID: accountID, bookID: bookID)
    tasks[key]?.cancel()
  }

  private func run(
    _ download: DAISYOnlineBookDownload,
    book: DAISYOnlineBookRef,
    key: String,
    bookFolder: URL,
    holding: URL
  ) async {
    let keepAlive = BackgroundKeepAlive(name: Self.backgroundTaskName) { [weak self] in
      self?.tasks[key]?.cancel()
    }
    defer {
      keepAlive.end()
      tasks[key] = nil
    }
    do {
      try await download.run(book, into: bookFolder, staging: Self.stagingFolder(in: holding)) { [weak self] step in
        self?.phases[key] = Self.phase(at: step)
      }
      // Cancelled as the last file landed: the reader asked for no book
      try Task.checkCancellation()
      phases[key] = .adding
      await finishImport(of: bookFolder, holding: holding, key: key)
    } catch {
      // A cancelled download ends quietly, whatever its fetch threw (URLSession throws its own error),
      // and so does one whose account was removed meanwhile (`DODPClient.retire`)
      guard !Task.isCancelled, !(error is CancellationError) else {
        phases[key] = nil
        return
      }
      Self.logger.warning("DAISY Online: a download failed: \(DODPLogDescription.of(error), privacy: .public)")
      phases[key] = .failed(Self.message(for: error))
    }
  }

  private static func phase(at step: DAISYOnlineBookDownload.Step) -> Phase {
    switch step {
    case .waitingForLibrary:
      return .waitingForLibrary
    case .files(let done, let total):
      return .downloading(file: min(done + 1, total), total: total)
    }
  }

  /// Hands the book to the import and says how it went. One the import didn't bring in can be downloaded
  /// again: the import has removed its files either way
  private func finishImport(of bookFolder: URL, holding: URL, key: String) async {
    guard let handOff else {
      Self.logger.error("DAISY Online: a book downloaded with nothing set up to import it")
      phases[key] = .failed("daisy_online_not_added".localized)
      return
    }
    switch await handOff(bookFolder, holding) {
    case .broughtIn:
      phases[key] = .added
    case .notBroughtIn:
      Self.logger.warning("DAISY Online: the import didn't bring a downloaded book in")
      phases[key] = .failed("daisy_online_not_added".localized)
    }
  }

  /// One folder per account and book, so a download started again finds what it already has
  private func holdingFolder(for key: String) -> URL {
    let name = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
    return holdingRoot.appendingPathComponent(name, isDirectory: true)
  }

  private static let backgroundTaskName = "daisy-online-download"

  private static func message(for error: Error) -> String {
    switch error {
    case DAISYOnlineDownloadPlan.Refusal.protected:
      return "daisy_online_error_protected".localized
    case DAISYOnlineDownloadPlan.Refusal.noAudio:
      return "hummingbird_no_audio".localized
    case DAISYOnlineBookDownload.Failure.notReady:
      return "daisy_online_error_not_ready".localized
    case is DAISYOnlineDownloadPlan.Refusal, is DAISYOnlineBookDownload.Failure, is DAISYOnlineFetchError:
      return "daisy_online_error_download".localized
    default:
      return DAISYOnlineErrorMessage.text(for: error)
    }
  }
}
