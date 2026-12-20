//
//  DAISYOnlineLoansTestCase.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// What the DAISY Online return tests share (fork): a library on disk, downloads through a stand-in
/// import that lands books with their loan marked, and the loans that give them back to the fake library
@MainActor
class DAISYOnlineLoansTestCase: DODPClientTestCase {
  var scratch: URL!
  var library: DAISYOnlineTestLibrary!
  var libraryService: LibraryServiceProtocolMock { library.service }
  var downloads: DAISYOnlineDownloads!
  var fetcher: DAISYOnlineFakeFetcher!
  var holdingRoot: URL { scratch.appendingPathComponent("Holding", isDirectory: true) }
  var loans: DAISYOnlineLoans!
  var failures: [DAISYOnlineLoans.Failure] = []
  /// Holds the stand-in import until the test opens it, when set
  var importGate: TestGate?
  var importOutcome = ImportOutcome.broughtIn

  let mark = DAISYOnlineLoanMark(accountID: "account", contentID: "120086")
  let book = DAISYOnlineBookRef(
    item: DODPContentItem(id: "120086", label: nil, lastModifiedDate: nil),
    isNew: false,
    isOnShelf: true
  )

  override func setUp() async throws {
    try await super.setUp()
    scratch = FileManager.default.temporaryDirectory.appendingPathComponent("DAISYOnlineLoansTests-\(UUID().uuidString)")
    library = try DAISYOnlineTestLibrary(in: scratch)
    fetcher = DAISYOnlineFakeFetcher()
    downloads = DAISYOnlineDownloads(
      fetcher: fetcher,
      holdingRoot: holdingRoot,
      pause: { _ in try Task.checkCancellation() }
    )
    // Lands the book in the library with its loan marked, as the import does
    downloads.setup { [weak self] bookFolder, _, source in
      await self?.importGate?.wait()
      guard let self, case .broughtIn = importOutcome else {
        return .notBroughtIn
      }
      let landed = library.folder.appendingPathComponent(bookFolder.lastPathComponent, isDirectory: true)
      try? FileManager.default.copyItem(at: bookFolder, to: landed)
      try? DAISYOnlineLoanMark(source: source)?.write(toBookFolder: landed)
      return .broughtIn
    }
    loans = library.loans(downloads: downloads, client: client)
    failures = []
    loans.onReturnFailed = { [weak self] in self?.failures.append($0) }
    importGate = nil
    importOutcome = .broughtIn
  }

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: scratch)  // A test that failed early made none
    loans = nil
    downloads = nil
    fetcher = nil
    library = nil
    try await super.tearDown()
  }

  // MARK: - Helpers

  func scriptOnLoan(requiresReturn: Bool = true) {
    DAISYOnlineTestLibrary.scriptOnLoan("120086", requiresReturn: requiresReturn, at: transport)
  }

  var returnsSent: Int { transport.sent(.returnContent).count }

  /// Whether the bookshelf still shows the book, listed by the library, after what was given back here
  var bookshelfShowsTheBook: Bool {
    !loans.returnedBooks.shelf([book], accountID: "account").isEmpty
  }

  /// The reader's Return, after a question that said the library copy goes too unless `toldOfCopies` is false
  func returnBook(toldOfCopies: Bool = true) async throws {
    try await loans.returnBook(book.id, accountID: "account", client: client, deletingLibraryCopies: toldOfCopies)
  }

  /// Downloads the book into the library, through the stand-in import
  func downloadIntoLibrary() async {
    transport.script(.getContentResources, .reply(Self.daisyBook))
    downloads.start(book, title: "Aliens Stole My Body", accountID: "account", client: client)
    await downloads.finished(accountID: "account", bookID: book.id)
  }

  /// A DAISY 2.02 book of one audio file
  static let daisyBook = DODPFixtures.resources([("ncc.html", "text/html", 1), ("01.mp3", "audio/mpeg", 1)])

  /// Starts downloading the book and holds it as the import gets it; the returned gate lets it go on
  func startDownloadHeldAtTheImport() async -> TestGate {
    let importing = TestGate()
    importGate = importing
    transport.script(.getContentResources, .reply(Self.daisyBook))
    downloads.start(book, title: "Aliens Stole My Body", accountID: "account", client: client)
    let handedOver = await importing.waiter()
    XCTAssertTrue(handedOver, "the book never reached the import")
    return importing
  }

  /// A download that failed part-way, leaving the files it got waiting
  func failADownloadLeavingFiles() async {
    fetcher.fails = ["01.mp3": URLError(.notConnectedToInternet)]
    await downloadIntoLibrary()
    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), .failed(URLError(.notConnectedToInternet).localizedDescription))
  }

  /// The reader deletes the book's last copy while a download of it, started again, is being added
  func deleteWhileADownloadIsBeingAdded() async {
    let importing = await startDownloadHeldAtTheImport()
    let deleting = Task { await loans.returnAfterDelete([mark.source]) }
    importing.open()
    await deleting.value
  }
}
