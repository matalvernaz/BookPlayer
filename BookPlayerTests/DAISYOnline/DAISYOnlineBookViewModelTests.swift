//
//  DAISYOnlineBookViewModelTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// One DAISY Online book's screen (fork): borrowing, what it says, and what VoiceOver hears
@MainActor
final class DAISYOnlineBookViewModelTests: DODPClientTestCase {
  private func viewModel(onShelf: Bool) -> DAISYOnlineBookViewModel {
    DAISYOnlineBookViewModel(
      book: DAISYOnlineBookRef(
        item: DODPContentItem(id: "120086-searchRef-D3_AUD_D2P", label: DODPLabel(text: "Aliens Stole My Body"), lastModifiedDate: nil),
        isNew: false,
        isOnShelf: onShelf
      ),
      client: client,
      accountID: "account",
      downloads: DAISYOnlineDownloads(fetcher: DAISYOnlineFakeFetcher(), holdingRoot: FileManager.default.temporaryDirectory)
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
}
