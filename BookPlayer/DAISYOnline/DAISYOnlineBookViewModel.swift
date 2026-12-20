//
//  DAISYOnlineBookViewModel.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// One book at a DAISY Online library (fork): its details, borrowing it when it was found by a search,
/// and downloading and returning it when it's on the reader's bookshelf.
@MainActor
final class DAISYOnlineBookViewModel: ObservableObject {
  /// Something to tell the reader in an alert
  struct Notice: Equatable {
    let title: String
    let message: String
  }

  let book: DAISYOnlineBookRef
  @Published private(set) var metadata: DODPContentMetadata?
  @Published private(set) var loadError: String?
  @Published private(set) var isBorrowing = false
  @Published private(set) var isReturning = false
  /// The book has gone back: the screen closes once the reader has read the notice
  @Published private(set) var wasReturned = false
  @Published var notice: Notice?
  /// What Return asks before it runs, while it's asking
  @Published var returnConfirmation: Notice?

  private let client: DODPClient
  private let accountID: String
  /// The library's name, as the account has it
  private let libraryName: String
  private let downloads: DAISYOnlineDownloads
  /// Nil where nothing can give books back: no Return is offered then
  private let loans: DAISYOnlineLoans?
  /// Whether the last Return question said the library copy goes too
  private var askedAboutLibraryCopy = false

  init(
    book: DAISYOnlineBookRef,
    client: DODPClient,
    accountID: String,
    libraryName: String,
    downloads: DAISYOnlineDownloads,
    loans: DAISYOnlineLoans? = nil
  ) {
    self.book = book
    self.client = client
    self.accountID = accountID
    self.libraryName = libraryName
    self.downloads = downloads
    self.loans = loans
  }

  var title: String { metadata?.title ?? book.title }

  /// The book's format as readers know it: "DAISY 3", "DAISY 2.02", else what the library calls it
  var formatName: String? {
    switch metadata?.format {
    case DODPContentFormat.daisy3?:
      return Self.daisy3Name
    case DODPContentFormat.daisy202?:
      return Self.daisy202Name
    case let other:
      return other
    }
  }

  /// The book's size in words ("98.3 MB"), when the library gives one
  var sizeText: String? {
    guard let size = metadata?.size, size > 0 else {
      return nil
    }
    return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
  }

  /// Product names, never translated
  private static let daisy3Name = "DAISY 3"
  private static let daisy202Name = "DAISY 2.02"

  /// The download's phase, when it has started
  var downloadPhase: DAISYOnlineDownloads.Phase? {
    downloads.phase(accountID: accountID, bookID: book.id)
  }

  /// Only a book on the bookshelf downloads, and not one the library says is protected or one going back
  var canDownload: Bool {
    guard book.isOnShelf, metadata?.isProtected != true, !isGoingBack else {
      return false
    }
    return Self.offersDownload(in: downloadPhase)
  }

  /// Return is offered for a book issued to the reader that its library takes back, and not while the
  /// import has it or it's already going back
  var canReturn: Bool {
    guard loans != nil, book.isOnShelf, !book.isNew, metadata?.requiresReturn != false, !isGoingBack else {
      return false
    }
    return downloadPhase != .adding
  }

  /// Being returned, from here or by a delete in the library, or returned from here already: the screen
  /// stays a moment under the notice that says so
  private var isGoingBack: Bool {
    wasReturned || downloads.isBeingReturned(accountID: accountID, bookID: book.id)
  }

  /// While it downloads, the download can be cancelled
  var isDownloading: Bool {
    Self.offersCancel(in: downloadPhase)
  }

  /// Download is offered before a download and after one failed: never while one runs, or once the
  /// import has the book
  static func offersDownload(in phase: DAISYOnlineDownloads.Phase?) -> Bool {
    switch phase {
    case nil, .failed:
      return true
    case .preparing, .waitingForLibrary, .downloading, .adding, .added:
      return false
    }
  }

  /// Cancel is offered while the library gets the book ready and while files come, and not once the
  /// import has them
  static func offersCancel(in phase: DAISYOnlineDownloads.Phase?) -> Bool {
    switch phase {
    case .preparing, .waitingForLibrary, .downloading:
      return true
    case nil, .adding, .added, .failed:
      return false
    }
  }

  /// The download's phase in words, when it has started
  var downloadStatus: String? {
    downloadPhase.map(Self.status)
  }

  static func status(of phase: DAISYOnlineDownloads.Phase) -> String {
    switch phase {
    case .preparing:
      return "hummingbird_preparing_download".localized
    case .waitingForLibrary:
      return "daisy_online_getting_ready".localized
    case .downloading(let file, let total):
      return String(format: "daisy_online_downloading_file".localized, file, total)
    case .adding:
      return "daisy_online_adding".localized
    case .added:
      return "daisy_online_added".localized
    case .failed(let message):
      return message
    }
  }

  /// What VoiceOver says when the download moves on: each new phase once, never each file, which would
  /// talk over everything else for a book of many files
  static func announcement(from old: DAISYOnlineDownloads.Phase?, to new: DAISYOnlineDownloads.Phase?) -> String? {
    guard let new, stage(of: old) != stage(of: new) else {
      return nil
    }
    return status(of: new)
  }

  /// A phase without its file count
  private static func stage(of phase: DAISYOnlineDownloads.Phase?) -> DAISYOnlineDownloads.Phase? {
    if case .downloading = phase {
      return .downloading(file: 0, total: 0)
    }
    return phase
  }

  func load() async {
    do {
      metadata = try await client.metadata(book.id)
      loadError = nil
    } catch {
      loadError = DAISYOnlineErrorMessage.text(for: error)
    }
  }

  /// Asks the library to lend the book. A library may answer with words instead of a yes (CELA: "The
  /// title is being processed and will be available in your bookshelf shortly"), shown as they came:
  /// they're its answer, not necessarily a failure
  func borrow() async {
    isBorrowing = true
    defer { isBorrowing = false }
    do {
      try await client.issue(book.id)
      // Given back earlier in this run and borrowed again: on the bookshelf for real
      loans?.returnedBooks.forget(accountID: accountID, bookID: book.id)
      notice = Notice(title: "daisy_online_borrow_button".localized, message: "daisy_online_borrowed".localized)
    } catch {
      notice = Notice(title: "daisy_online_library_says".localized, message: DAISYOnlineErrorMessage.text(for: error))
    }
  }

  func download() {
    downloads.start(book, title: title, accountID: accountID, client: client)
  }

  func cancelDownload() {
    downloads.cancel(accountID: accountID, bookID: book.id)
  }

  /// Asks before Return runs, saying the library copy goes too when there is one
  func askToReturn() async {
    var message = String(format: "daisy_online_return_confirm_message".localized, libraryName)
    askedAboutLibraryCopy = await loans?.hasLibraryCopy(accountID: accountID, bookID: book.id) == true
    if askedAboutLibraryCopy {
      message += " " + "daisy_online_return_confirm_library_copy".localized
    }
    returnConfirmation = Notice(title: String(format: "daisy_online_return_confirm_title".localized, title), message: message)
  }

  /// Gives the book back, its copies here first. A failure keeps the screen open and says why; a copy
  /// that landed while the reader was asked has them asked again, now saying it goes too
  func returnBook() async {
    guard let loans else {
      return
    }
    isReturning = true
    defer { isReturning = false }
    do {
      try await loans.returnBook(book.id, accountID: accountID, client: client, deletingLibraryCopies: askedAboutLibraryCopy)
      wasReturned = true
      notice = Notice(title: title, message: String(format: "daisy_online_returned".localized, libraryName))
    } catch DAISYOnlineLoans.Refusal.copyInLibrary {
      await askToReturn()
    } catch {
      notice = Notice(
        title: String(format: "daisy_online_return_failed_title".localized, title),
        message: DAISYOnlineErrorMessage.text(for: error)
      )
    }
  }
}
