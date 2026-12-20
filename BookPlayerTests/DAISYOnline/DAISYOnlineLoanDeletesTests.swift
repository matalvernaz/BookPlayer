//
//  DAISYOnlineLoanDeletesTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import BookPlayerKit
import XCTest

/// Giving a DAISY Online book back when the reader deletes its last copy in the library (fork): kept on
/// loan while another copy remains, and the reader told when it couldn't go back
@MainActor
final class DAISYOnlineLoanDeletesTests: DAISYOnlineLoansTestCase {
  func testADeleteOfTheLastCopyGivesTheBookBack() async {
    scriptOnLoan()

    await loans.returnAfterDelete([mark.source])

    XCTAssertEqual(returnsSent, 1)
    XCTAssertTrue(failures.isEmpty)
    XCTAssertFalse(bookshelfShowsTheBook, "off the bookshelf while the library still lists it")
  }

  func testADeleteKeepsTheLoanWhileAnotherCopyRemains() async throws {
    try library.placeCopy(at: "Elsewhere/Aliens Stole My Body", mark: mark)
    scriptOnLoan()

    await loans.returnAfterDelete([mark.source])

    XCTAssertEqual(returnsSent, 0)
    XCTAssertTrue(library.exists("Elsewhere/Aliens Stole My Body"))
  }

  func testADeleteWaitsForADownloadStartedAgainAndKeepsTheLoanWhenItLands() async {
    scriptOnLoan()

    await deleteWhileADownloadIsBeingAdded()

    XCTAssertEqual(returnsSent, 0)
    XCTAssertTrue(library.exists("Aliens Stole My Body"))
    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), .added)
  }

  func testADeleteReturnsOnceWhenTheDownloadStartedAgainIsntBroughtIn() async {
    importOutcome = .notBroughtIn
    scriptOnLoan()

    await deleteWhileADownloadIsBeingAdded()

    XCTAssertEqual(returnsSent, 1)
    XCTAssertNil(downloads.phase(accountID: "account", bookID: book.id), "the failed download is forgotten")
  }

  func testADeleteThatCantReturnTellsTheReaderTheBookIsStillOnTheBookshelf() async {
    scriptOnLoan()
    transport.script(.returnContent, .reply(DODPFixtures.result(.returnContent, "false")))

    await loans.returnAfterDelete([mark.source])

    XCTAssertTrue(bookshelfShowsTheBook, "a book the library didn't take back stays on the bookshelf")
    XCTAssertEqual(failures.count, 1)
    XCTAssertEqual(failures.first?.title, String(format: "daisy_online_return_failed_title".localized, "Aliens Stole My Body"))
    XCTAssertEqual(
      failures.first?.message,
      String(format: "daisy_online_return_failed_message".localized, "daisy_online_error_library".localized)
    )
  }

  func testADeleteWhoseWaitingFilesCantBeRemovedIsntReturnedAndSaysSo() async throws {
    await failADownloadLeavingFiles()
    scriptOnLoan()
    let locked = try ReadOnlyFolder(holdingRoot)
    defer { locked.restore() }

    await loans.returnAfterDelete([mark.source])

    XCTAssertEqual(returnsSent, 0)
    XCTAssertEqual(failures.map(\.message), [
      String(format: "daisy_online_return_failed_message".localized, "daisy_online_error_copy_not_removed".localized),
    ])
  }

  func testADeleteForAnAccountThatsGoneSaysSo() async {
    await loans.returnAfterDelete([DAISYOnlineLoanMark(accountID: "gone", contentID: "120086").source])

    XCTAssertEqual(
      failures,
      [DAISYOnlineLoans.failure(title: nil, message: "daisy_online_return_no_account".localized)]
    )
    XCTAssertTrue(transport.sent.isEmpty)
  }

  func testADeleteOfABookNotOnLoanSendsNothing() async {
    transport.answerContentListsByID([DODPContentListID.issued: .reply(DODPFixtures.contentList(ids: []))])

    await loans.returnAfterDelete([mark.source])

    XCTAssertEqual(returnsSent, 0)
    XCTAssertTrue(failures.isEmpty)
  }

  func testOtherServersBooksAreLeftAlone() async {
    await loans.returnAfterDelete([MediaServerSourceInfo(kind: .hummingbird, connectionId: "account", itemId: "120086")])

    XCTAssertTrue(transport.sent.isEmpty)
  }

  func testTheLibrarysDeleteReachesTheLoansThroughItsNotice() async {
    scriptOnLoan()
    loans.startListening()

    NotificationCenter.default.post(
      name: .mediaServerItemsDeleted,
      object: nil,
      userInfo: [MediaServerDeletion.entriesKey: [mark.source]]
    )

    let deadline = Date().addingTimeInterval(TestGate.arrivalLimit)
    while returnsSent == 0, Date() < deadline {
      await Task.yield()
    }
    XCTAssertEqual(returnsSent, 1)
  }
}
