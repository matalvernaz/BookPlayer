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
  /// Books being returned, by key: none of them starts downloading meanwhile
  private(set) var returning: Set<String> = []

  @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
  private nonisolated let fetcher: DAISYOnlineFileFetching
  private nonisolated let holdingRoot: URL
  /// The wait before asking a library again for a book it hasn't got ready
  private nonisolated let pause: DODPPause
  /// Gives a finished book to the import, which records `source` as where it came from and marks the
  /// loan in it, and waits for it to end. The import owns `ownedRoot` from then on and removes it,
  /// whatever happens
  @ObservationIgnored private var handOff: HandOff?

  typealias HandOff = (_ bookFolder: URL, _ ownedRoot: URL, _ source: MediaServerSourceInfo) async -> ImportOutcome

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
  func setup(importManager: ImportManager, libraryService: LibraryServiceProtocol, sourceStore: MediaServerSourceStore) {
    handOff = { bookFolder, ownedRoot, source in
      let operation = ImportOperation(
        files: [bookFolder],
        libraryService: libraryService,
        ownedSourceRoot: ownedRoot,
        mediaServerSourceStore: sourceStore,
        landingSource: source
      )
      return await ImportOutcome.of(operation) {
        importManager.operationPublisher.send(operation)
      }
    }
  }

  /// Tests stand in for the import
  func setup(handOff: @escaping HandOff) {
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

  /// Starts downloading `book`, unless it's downloading already or being returned. `title` names the
  /// book's folder
  func start(_ book: DAISYOnlineBookRef, title: String, accountID: String, client: DODPClient) {
    let key = Self.key(accountID: accountID, bookID: book.id)
    guard tasks[key] == nil, !returning.contains(key) else {
      return
    }
    phases[key] = .preparing
    let holding = holdingFolder(for: key)
    let bookFolder = holding.appendingPathComponent(
      MediaServerDownloadFolders.folderName(title: title, fallback: book.id),
      isDirectory: true
    )
    let download = DAISYOnlineBookDownload(client: client, fetcher: fetcher, pause: pause)
    let source = DAISYOnlineLoanMark(accountID: accountID, contentID: book.id).source
    tasks[key] = Task { [weak self] in
      await self?.run(download, book: book, key: key, bookFolder: bookFolder, holding: holding, source: source)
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

  /// Whether a download of the book is running, its import included
  func isRunning(accountID: String, bookID: String) -> Bool {
    tasks[Self.key(accountID: accountID, bookID: bookID)] != nil
  }

  // MARK: - Returns

  /// Holds a book while it's returned, so it doesn't start downloading again meanwhile. False when it's
  /// already being returned: one return at a time
  func holdForReturn(accountID: String, bookID: String) -> Bool {
    returning.insert(Self.key(accountID: accountID, bookID: bookID)).inserted
  }

  func releaseFromReturn(accountID: String, bookID: String) {
    returning.remove(Self.key(accountID: accountID, bookID: bookID))
  }

  func isBeingReturned(accountID: String, bookID: String) -> Bool {
    returning.contains(Self.key(accountID: accountID, bookID: bookID))
  }

  /// A download of a book being discarded still runs
  struct StillRunning: Error {}

  /// Forgets a book that's going back to its library: the files it has waiting here, then its phase.
  /// Throws while a download of it runs, or when its files can't be removed: DODP wants a book's files
  /// gone before it's returned
  func discard(accountID: String, bookID: String) throws {
    let key = Self.key(accountID: accountID, bookID: bookID)
    guard tasks[key] == nil else {
      throw StillRunning()
    }
    let holding = holdingFolder(for: key)
    if FileManager.default.fileExists(atPath: holding.path) {
      try FileManager.default.removeItem(at: holding)
    }
    phases[key] = nil
  }

  /// A failure here leaves files in Caches, which the system may clear: logged, nothing for the reader
  /// to do about it
  private func removeHoldingFolder(_ holding: URL) {
    guard FileManager.default.fileExists(atPath: holding.path) else {
      return
    }
    do {
      try FileManager.default.removeItem(at: holding)
    } catch {
      // The error's own words name the folder, which is named after the book's id
      let error = error as NSError
      Self.logger.warning("DAISY Online: a book's waiting files couldn't be removed: \(error.domain, privacy: .public) \(error.code)")
    }
  }

  private func run(
    _ download: DAISYOnlineBookDownload,
    book: DAISYOnlineBookRef,
    key: String,
    bookFolder: URL,
    holding: URL,
    source: MediaServerSourceInfo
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
      await finishImport(of: bookFolder, holding: holding, key: key, source: source)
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
  /// again: the import has removed its files either way. Files that hold no DAISY book never go to the
  /// import, which would bring them in as loose audio nothing ties to the loan: deleting them couldn't
  /// return it, and returning it couldn't find them
  private func finishImport(of bookFolder: URL, holding: URL, key: String, source: MediaServerSourceInfo) async {
    guard DAISYPackageImporter().containsBook(in: bookFolder) else {
      Self.logger.warning("DAISY Online: a downloaded book holds no DAISY book, not imported")
      removeHoldingFolder(holding)
      phases[key] = .failed("daisy_online_error_not_daisy".localized)
      return
    }
    guard let handOff else {
      Self.logger.error("DAISY Online: a book downloaded with nothing set up to import it")
      phases[key] = .failed("daisy_online_not_added".localized)
      return
    }
    switch await handOff(bookFolder, holding, source) {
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
