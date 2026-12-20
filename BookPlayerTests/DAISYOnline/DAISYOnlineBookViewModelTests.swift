//
//  DAISYOnlineBookViewModelTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// One DAISY Online book's screen (fork): borrowing, returning, what it says, and what VoiceOver hears
@MainActor
final class DAISYOnlineBookViewModelTests: DODPClientTestCase {
  private var scratch: URL!
  private var library: DAISYOnlineTestLibrary!
  private var downloads: DAISYOnlineDownloads!

  override func setUp() async throws {
    try await super.setUp()
    scratch = FileManager.default.temporaryDirectory.appendingPathComponent("DAISYOnlineBookViewModelTests-\(UUID().uuidString)")
    library = try DAISYOnlineTestLibrary(in: scratch)
    downloads = DAISYOnlineDownloads(fetcher: DAISYOnlineFakeFetcher(), holdingRoot: scratch.appendingPathComponent("Holding"))
  }

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: scratch)  // A test that failed early made none
    library = nil
    downloads = nil
    try await super.tearDown()
  }

  private let bookID = "120086"

  private func viewModel(onShelf: Bool, isNew: Bool = false, canReturn: Bool = true, loans: DAISYOnlineLoans? = nil) -> DAISYOnlineBookViewModel {
    DAISYOnlineBookViewModel(
      book: DAISYOnlineBookRef(
        item: DODPContentItem(id: bookID, label: DODPLabel(text: "Aliens Stole My Body"), lastModifiedDate: nil),
        isNew: isNew,
        isOnShelf: onShelf
      ),
      client: client,
      accountID: "account",
      libraryName: "CELA",
      downloads: downloads,
      loans: loans ?? (canReturn ? library.loans(downloads: downloads, client: client) : nil)
    )
  }

  func testCELAsBeingProcessedAnswerIsShownAsTheLibrarysWords() async {
    transport.script(.issueContent, .reply(DODPFixtures.celaBorrowBeingProcessed, status: 500))
    let book = viewModel(onShelf: false)

    await book.borrow()

    XCTAssertEqual(book.notice?.title, "daisy_online_library_says".localized)
    XCTAssertEqual(
      book.notice?.message,
      "The title is being processed and will be available in your bookshelf shortly. Please check your bookshelf in few minutes."
    )
    XCTAssertFalse(book.isBorrowing)
    XCTAssertEqual(transport.sent(.issueContent).count, 1, "a borrow is never asked twice")
  }

  func testBorrowingABookGivenBackEarlierPutsItBackOnTheBookshelf() async {
    let loans = library.loans(downloads: downloads, client: client)
    loans.returnedBooks.record(accountID: "account", bookID: bookID)
    let book = viewModel(onShelf: false, loans: loans)

    await book.borrow()

    let listed = DAISYOnlineBookRef(item: DODPContentItem(id: bookID, label: nil, lastModifiedDate: nil), isNew: false, isOnShelf: true)
    XCTAssertEqual(loans.returnedBooks.shelf([listed], accountID: "account").map(\.id), [bookID])
  }

  func testABorrowTheLibraryTakesSaysTheBookIsOnTheShelf() async {
    let book = viewModel(onShelf: false)

    await book.borrow()

    XCTAssertEqual(book.notice?.message, "daisy_online_borrowed".localized)
  }

  func testOnlyABookOnTheShelfDownloads() async {
    transport.script(.getContentMetadata, .reply(DODPFixtures.celaBookMetadata))
    let found = viewModel(onShelf: false)
    let shelved = viewModel(onShelf: true)
    await shelved.load()

    XCTAssertFalse(found.canDownload)
    XCTAssertTrue(shelved.canDownload)
    XCTAssertEqual(shelved.title, "Aliens Stole My Body")
    XCTAssertEqual(shelved.formatName, "DAISY 3")
  }

  func testVoiceOverHearsEachStageOnceNotEachFile() {
    let announce = DAISYOnlineBookViewModel.announcement

    XCTAssertEqual(announce(nil, .preparing), "hummingbird_preparing_download".localized)
    XCTAssertEqual(announce(.preparing, .waitingForLibrary), "daisy_online_getting_ready".localized)
    XCTAssertEqual(
      announce(.preparing, .downloading(file: 1, total: 40)),
      String(format: "daisy_online_downloading_file".localized, 1, 40)
    )
    XCTAssertNil(announce(.downloading(file: 1, total: 40), .downloading(file: 2, total: 40)))
    XCTAssertEqual(announce(.downloading(file: 40, total: 40), .adding), "daisy_online_adding".localized)
    XCTAssertEqual(announce(.adding, .added), "daisy_online_added".localized)
    XCTAssertEqual(announce(.downloading(file: 3, total: 40), .failed("Gone")), "Gone")
    XCTAssertNil(announce(.added, nil))
  }

  func testDownloadComesBackOnlyAfterAFailureAndCancelOnlyWhileFilesCome() {
    let phases: [DAISYOnlineDownloads.Phase?] = [
      nil, .preparing, .waitingForLibrary, .downloading(file: 1, total: 2), .adding, .added, .failed("Gone"),
    ]

    XCTAssertEqual(phases.map(DAISYOnlineBookViewModel.offersDownload), [true, false, false, false, false, false, true])
    XCTAssertEqual(phases.map(DAISYOnlineBookViewModel.offersCancel), [false, true, true, true, false, false, false])
  }

  // MARK: - Return

  func testReturnIsOfferedOnlyForAnIssuedBookWithSomewhereToReturnIt() {
    XCTAssertTrue(viewModel(onShelf: true).canReturn)
    XCTAssertFalse(viewModel(onShelf: false).canReturn, "a search result isn't on loan")
    XCTAssertFalse(viewModel(onShelf: true, isNew: true).canReturn, "lent but not issued yet")
    XCTAssertFalse(viewModel(onShelf: true, canReturn: false).canReturn)
  }

  func testReturnIsntOfferedForABookTheLibraryKeeps() async {
    DAISYOnlineTestLibrary.scriptOnLoan(bookID, requiresReturn: false, at: transport)
    let book = viewModel(onShelf: true)

    await book.load()

    XCTAssertFalse(book.canReturn)
  }

  func testReturnIsntOfferedWhileTheBookIsGoingBack() {
    let book = viewModel(onShelf: true)
    XCTAssertTrue(downloads.holdForReturn(accountID: "account", bookID: bookID))

    XCTAssertFalse(book.canReturn)
    XCTAssertFalse(book.canDownload)
  }

  func testTheConfirmationSaysTheLibraryCopyGoesTooOnlyWhenThereIsOne() async throws {
    let book = viewModel(onShelf: true)
    let withoutCopy = String(format: "daisy_online_return_confirm_message".localized, "CELA")

    await book.askToReturn()
    XCTAssertEqual(book.returnConfirmation?.title, String(format: "daisy_online_return_confirm_title".localized, "Aliens Stole My Body"))
    XCTAssertEqual(book.returnConfirmation?.message, withoutCopy)

    try library.placeCopy(at: "Aliens Stole My Body", mark: DAISYOnlineLoanMark(accountID: "account", contentID: bookID))
    await book.askToReturn()
    XCTAssertEqual(book.returnConfirmation?.message, withoutCopy + " " + "daisy_online_return_confirm_library_copy".localized)
  }

  func testAReturnedBookSaysSoAndTheScreenCanClose() async {
    DAISYOnlineTestLibrary.scriptOnLoan(bookID, at: transport)
    let book = viewModel(onShelf: true)

    await book.returnBook()

    XCTAssertTrue(book.wasReturned)
    XCTAssertFalse(book.isReturning)
    XCTAssertFalse(book.canReturn, "nothing more to give back under the notice")
    XCTAssertFalse(book.canDownload, "a returned book isn't the reader's to download")
    XCTAssertEqual(book.notice?.message, String(format: "daisy_online_returned".localized, "CELA"))
    XCTAssertEqual(transport.sent(.returnContent).count, 1)
  }

  /// A download landed while the reader was asked: they're asked again, now told its copy goes too
  func testACopyThatLandsWhileTheReaderIsAskedHasThemAskedAgain() async throws {
    DAISYOnlineTestLibrary.scriptOnLoan(bookID, at: transport)
    let book = viewModel(onShelf: true)
    await book.askToReturn()
    try library.placeCopy(at: "Aliens Stole My Body", mark: DAISYOnlineLoanMark(accountID: "account", contentID: bookID))

    await book.returnBook()

    XCTAssertFalse(book.wasReturned)
    XCTAssertNil(book.notice)
    XCTAssertEqual(
      book.returnConfirmation?.message,
      String(format: "daisy_online_return_confirm_message".localized, "CELA") + " " + "daisy_online_return_confirm_library_copy".localized
    )
    XCTAssertTrue(library.exists("Aliens Stole My Body"))
    XCTAssertEqual(transport.sent(.returnContent).count, 0)
  }

  func testAReturnTheLibraryRefusesSaysWhyAndKeepsTheScreen() async {
    DAISYOnlineTestLibrary.scriptOnLoan(bookID, at: transport)
    transport.script(.returnContent, .reply(DODPFixtures.result(.returnContent, "false")))
    let book = viewModel(onShelf: true)

    await book.returnBook()

    XCTAssertFalse(book.wasReturned)
    XCTAssertEqual(book.notice?.title, String(format: "daisy_online_return_failed_title".localized, "Aliens Stole My Body"))
    XCTAssertEqual(book.notice?.message, "daisy_online_error_library".localized)
  }
}
