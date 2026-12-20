//
//  DAISYOnlineLoans.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Combine
import Foundation

/// Gives DAISY Online books back to their libraries (fork): from a book's Return, and when the reader
/// deletes the last copy of a downloaded book. DODP wants a book's files gone before it's returned
/// (5.2.3), so Return deletes its copies here first, and only once the library has said it will take it.
/// A book is held while it's returned (`DAISYOnlineDownloads.holdForReturn`): it doesn't start
/// downloading meanwhile, and it's never returned twice at once.
@MainActor
final class DAISYOnlineLoans: BPLogger {
  /// Why Return didn't run
  enum Refusal: Error, Equatable {
    /// The import has the book: it would land in the library after the return
    case stillBeingAdded
    case alreadyReturning
    /// The library doesn't take this book back
    case kept
    /// A copy is in the library now, which the reader wasn't told would be deleted: they're asked again
    case copyInLibrary
  }

  /// A copy in the library couldn't be deleted, so nothing was sent to the library
  struct CopyNotRemoved: Error {}

  /// A return the reader's delete started that didn't go through, in words for the reader
  struct Failure: Equatable {
    let title: String
    let message: String
  }

  /// The client for a saved account; nil once the account is gone
  typealias ClientLookup = @MainActor (_ accountID: String) throws -> DODPClient?

  private let downloads: DAISYOnlineDownloads
  private let copies: DAISYOnlineLibraryCopies
  private let lookUpClient: ClientLookup
  /// Tells the reader about a failed return that their delete started
  var onReturnFailed: ((Failure) -> Void)?
  /// What went back, for the bookshelf to leave out while the library still lists it
  let returnedBooks = DAISYOnlineReturnedBooks()
  private var deletes: AnyCancellable?

  init(downloads: DAISYOnlineDownloads, copies: DAISYOnlineLibraryCopies, client: @escaping ClientLookup) {
    self.downloads = downloads
    self.copies = copies
    self.lookUpClient = client
  }

  /// Returns books whose last copy the reader deletes from now on. Told by `.mediaServerItemsDeleted`,
  /// which only the reader's own deletes post
  func startListening() {
    deletes = NotificationCenter.default.publisher(for: .mediaServerItemsDeleted)
      .compactMap { $0.userInfo?[MediaServerDeletion.entriesKey] as? [MediaServerSourceInfo] }
      .receive(on: DispatchQueue.main)
      .sink { [weak self] entries in
        Task { @MainActor [weak self] in
          await self?.returnAfterDelete(entries)
        }
      }
  }

  /// Whether a copy of the book is in the library, for Return to say it's deleted too
  func hasLibraryCopy(accountID: String, bookID: String) async -> Bool {
    await !copies.paths(of: DAISYOnlineLoanMark(accountID: accountID, contentID: bookID)).isEmpty
  }

  // MARK: - Return

  /// The reader's Return: stops a download of the book, deletes its copies in the library, then gives
  /// it back. Nothing is deleted until the library has said the book is on loan, or isn't on the
  /// bookshelf anymore (then its copies go and nothing is sent). `deletingLibraryCopies` says whether
  /// the reader was told a library copy goes too: one found when they weren't (a download landed while
  /// they were asked) refuses, so they can be asked again
  func returnBook(_ bookID: String, accountID: String, client: DODPClient, deletingLibraryCopies: Bool) async throws {
    if case .adding = downloads.phase(accountID: accountID, bookID: bookID) {
      throw Refusal.stillBeingAdded
    }
    guard downloads.holdForReturn(accountID: accountID, bookID: bookID) else {
      throw Refusal.alreadyReturning
    }
    defer { downloads.releaseFromReturn(accountID: accountID, bookID: bookID) }
    // Not adding, so a running download is still fetching: cancelled, it ends before its import
    downloads.cancel(accountID: accountID, bookID: bookID)
    await downloads.finished(accountID: accountID, bookID: bookID)

    let mark = DAISYOnlineLoanMark(accountID: accountID, contentID: bookID)
    let paths = await copies.paths(of: mark)
    if !paths.isEmpty, !deletingLibraryCopies {
      throw Refusal.copyInLibrary
    }
    let status = try await DAISYOnlineLoanStatus.of(bookID, at: client)
    if status == .kept {
      throw Refusal.kept
    }
    try removeCopies(at: paths, of: mark)
    if case .onLoan = status {
      try await client.giveBack(bookID)
    }
    returnedBooks.record(accountID: accountID, bookID: bookID)
    Self.logger.info("DAISY Online: a book was returned")
  }

  /// Deletes the book's copies in the library, then the files a download left waiting
  private func removeCopies(at paths: [String], of mark: DAISYOnlineLoanMark) throws {
    try asCopyNotRemoved {
      try copies.remove(paths, markedWith: mark)
      try downloads.discard(accountID: mark.accountID, bookID: mark.contentID)
    }
  }

  /// Runs `remove`, and throws `CopyNotRemoved` when it fails. Logged by code alone: a file error's own
  /// words name the folder, which is the book's title or id
  private func asCopyNotRemoved(_ remove: () throws -> Void) throws {
    do {
      try remove()
    } catch {
      let error = error as NSError
      Self.logger.error("DAISY Online: a copy of a book being returned couldn't be deleted: \(error.domain, privacy: .public) \(error.code)")
      throw CopyNotRemoved()
    }
  }

  // MARK: - Deletes

  /// Gives back the DAISY Online books among `entries`, whose last copy the reader just deleted
  func returnAfterDelete(_ entries: [MediaServerSourceInfo]) async {
    for mark in entries.compactMap(DAISYOnlineLoanMark.init(source:)) {
      await returnAfterDelete(mark)
    }
  }

  /// A book already being returned is left to that return. One the reader started downloading again is
  /// waited for: a copy it brings in keeps the loan
  private func returnAfterDelete(_ mark: DAISYOnlineLoanMark) async {
    let accountID = mark.accountID
    let bookID = mark.contentID
    guard downloads.holdForReturn(accountID: accountID, bookID: bookID) else {
      Self.logger.info("DAISY Online: a deleted book is already being returned")
      return
    }
    defer { downloads.releaseFromReturn(accountID: accountID, bookID: bookID) }
    await downloads.finished(accountID: accountID, bookID: bookID)
    guard await copies.paths(of: mark).isEmpty else {
      Self.logger.info("DAISY Online: a deleted book has another copy in the library, kept on loan")
      return
    }

    var title: String?
    do {
      try asCopyNotRemoved { try downloads.discard(accountID: accountID, bookID: bookID) }
      guard let client = try lookUpClient(accountID) else {
        Self.logger.warning("DAISY Online: a deleted book's account is gone, not returned")
        onReturnFailed?(Self.failure(title: nil, message: "daisy_online_return_no_account".localized))
        return
      }
      let status = try await DAISYOnlineLoanStatus.of(bookID, at: client)
      guard case .onLoan(let bookTitle) = status else {
        Self.logger.info("DAISY Online: a deleted book isn't on loan, nothing to return")
        return
      }
      title = bookTitle
      try await client.giveBack(bookID)
      returnedBooks.record(accountID: accountID, bookID: bookID)
      Self.logger.info("DAISY Online: a deleted book was returned")
    } catch {
      Self.logger.warning("DAISY Online: a deleted book couldn't be returned: \(DODPLogDescription.of(error), privacy: .public)")
      onReturnFailed?(Self.failure(title: title, message: DAISYOnlineErrorMessage.text(for: error)))
    }
  }

  /// Names the book when the library gave its title, and says it's still on the bookshelf
  static func failure(title: String?, message: String) -> Failure {
    Failure(
      title: title.map { String(format: "daisy_online_return_failed_title".localized, $0) }
        ?? "daisy_online_return_failed_untitled".localized,
      message: String(format: "daisy_online_return_failed_message".localized, message)
    )
  }
}
