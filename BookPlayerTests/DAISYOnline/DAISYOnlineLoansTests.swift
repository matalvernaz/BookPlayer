//
//  DAISYOnlineLoansTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// Giving a DAISY Online book back from its Return (fork): never deleting anything before the library has
/// said the book is on loan, deleting its copies before it goes, and never returning it twice at once
@MainActor
final class DAISYOnlineLoansTests: DAISYOnlineLoansTestCase {
  func testReturnDeletesTheDownloadedCopyFirstThenGivesTheBookBack() async throws {
    await downloadIntoLibrary()
    XCTAssertTrue(library.exists("Aliens Stole My Body"), "the download landed")
    scriptOnLoan()
    var returnsSentAtTheDelete: Int?
    let delete = libraryService.deleteModeClosure
    libraryService.deleteModeClosure = { [weak self] items, mode in
      returnsSentAtTheDelete = self?.returnsSent
      try delete?(items, mode)
    }

    try await returnBook()

    XCTAssertEqual(libraryService.deleteModeReceivedArguments?.items.map(\.relativePath), ["Aliens Stole My Body"])
    XCTAssertEqual(libraryService.deleteModeReceivedArguments?.mode, .deep)
    XCTAssertEqual(returnsSentAtTheDelete, 0, "the copy goes before the book is given back")
    XCTAssertEqual(returnsSent, 1)
    XCTAssertFalse(library.exists("Aliens Stole My Body"))
    XCTAssertNil(downloads.phase(accountID: "account", bookID: book.id), "the bookshelf no longer says it's in the library")
    XCTAssertFalse(downloads.isBeingReturned(accountID: "account", bookID: book.id))
    XCTAssertFalse(bookshelfShowsTheBook, "off the bookshelf while the library still lists it")
  }

  func testNothingIsDeletedWhenTheLibraryCantSayTheBookIsOnLoan() async throws {
    try library.placeCopy(at: "Aliens Stole My Body", mark: mark)
    transport.answerContentListsByID([DODPContentListID.issued: .fail(URLError(.notConnectedToInternet))])

    do {
      try await returnBook()
      XCTFail("a return the library couldn't be asked about went ahead")
    } catch {}

    XCTAssertTrue(library.exists("Aliens Stole My Body"))
    XCTAssertEqual(returnsSent, 0)
    XCTAssertFalse(downloads.isBeingReturned(accountID: "account", bookID: book.id), "the hold is let go")
    XCTAssertTrue(bookshelfShowsTheBook)
  }

  func testABookTheLibraryKeepsIsNeitherDeletedNorSentBack() async throws {
    try library.placeCopy(at: "Aliens Stole My Body", mark: mark)
    scriptOnLoan(requiresReturn: false)

    do {
      try await returnBook()
      XCTFail("a book the library keeps was returned")
    } catch {
      XCTAssertEqual(error as? DAISYOnlineLoans.Refusal, .kept)
    }

    XCTAssertTrue(library.exists("Aliens Stole My Body"))
    XCTAssertEqual(returnsSent, 0)
  }

  func testABookOffTheBookshelfHasItsCopyDeletedAndNothingSent() async throws {
    try library.placeCopy(at: "Aliens Stole My Body", mark: mark)
    transport.answerContentListsByID([DODPContentListID.issued: .reply(DODPFixtures.contentList(ids: []))])

    try await returnBook()

    XCTAssertFalse(library.exists("Aliens Stole My Body"))
    XCTAssertEqual(returnsSent, 0, "DODP refuses a return of a book that isn't issued")
  }

  /// Paging that stopped short says nothing about a book that wasn't in what came
  func testNothingIsDeletedWhenTheBookshelfCameOnlyInPart() async throws {
    try library.placeCopy(at: "Aliens Stole My Body", mark: mark)
    transport.answerContentListsByID([DODPContentListID.issued: .reply(DODPFixtures.contentList(ids: ["999"], total: 5))])

    do {
      try await returnBook()
      XCTFail("a part of the bookshelf was taken as all of it")
    } catch {
      XCTAssertTrue(error is DAISYOnlineLoanStatus.IncompleteBookshelf)
    }

    XCTAssertTrue(library.exists("Aliens Stole My Body"))
    XCTAssertEqual(returnsSent, 0)
  }

  func testWaitingFilesThatCantBeRemovedStopTheReturn() async throws {
    await failADownloadLeavingFiles()
    scriptOnLoan()
    let locked = try ReadOnlyFolder(holdingRoot)
    defer { locked.restore() }

    do {
      try await returnBook()
      XCTFail("returned with its files still here")
    } catch {
      XCTAssertTrue(error is DAISYOnlineLoans.CopyNotRemoved)
    }

    XCTAssertEqual(returnsSent, 0)
  }

  func testACopyThatCantBeDeletedStopsTheReturn() async throws {
    try library.placeCopy(at: "Aliens Stole My Body", mark: mark)
    scriptOnLoan()
    libraryService.deleteModeClosure = { _, _ in throw CocoaError(.fileWriteNoPermission) }

    do {
      try await returnBook()
      XCTFail("returned with its copy still here")
    } catch {
      XCTAssertTrue(error is DAISYOnlineLoans.CopyNotRemoved)
    }

    XCTAssertEqual(returnsSent, 0)
  }

  /// A download landed while the reader was asked, and the question didn't say its copy goes too
  func testACopyTheReaderWasntToldAboutStopsTheReturn() async throws {
    try library.placeCopy(at: "Aliens Stole My Body", mark: mark)
    scriptOnLoan()

    do {
      try await returnBook(toldOfCopies: false)
      XCTFail("deleted a copy the reader wasn't told about")
    } catch {
      XCTAssertEqual(error as? DAISYOnlineLoans.Refusal, .copyInLibrary)
    }

    XCTAssertTrue(library.exists("Aliens Stole My Body"))
    XCTAssertFalse(transport.operations.contains(.getContentList), "nothing is asked")
  }

  /// The walk runs off the main actor: by the time a copy is deleted, another book can be at its path
  func testAFolderNoLongerMarkedIsNeverDeleted() throws {
    try library.placeCopy(at: "Aliens Stole My Body", mark: DAISYOnlineLoanMark(accountID: "account", contentID: "999"))

    XCTAssertThrowsError(try library.copies().remove(["Aliens Stole My Body"], markedWith: mark)) { error in
      XCTAssertTrue(error is DAISYOnlineLibraryCopies.NoLongerACopy)
    }

    XCTAssertTrue(library.exists("Aliens Stole My Body"))
    XCTAssertFalse(libraryService.deleteModeCalled)
  }

  /// Found by the mark wherever the reader moved it; another book at any path is never touched
  func testOnlyFoldersMarkedWithThisLoanAreDeleted() async throws {
    try library.placeCopy(at: "Kids/Aliens Stole My Body", mark: mark)
    try library.placeCopy(at: ".Reading/Aliens Stole My Body", mark: mark)
    try library.placeCopy(at: "Aliens Stole My Body", mark: nil)
    try library.placeCopy(at: "Other Book", mark: DAISYOnlineLoanMark(accountID: "account", contentID: "999"))
    try library.placeCopy(at: "Other Account", mark: DAISYOnlineLoanMark(accountID: "another", contentID: "120086"))
    scriptOnLoan()

    try await returnBook()

    XCTAssertFalse(library.exists("Kids/Aliens Stole My Body"))
    XCTAssertFalse(library.exists(".Reading/Aliens Stole My Body"), "a folder the reader named with a dot is theirs")
    XCTAssertTrue(library.exists("Kids"))
    XCTAssertTrue(library.exists("Aliens Stole My Body"), "a folder at the old path with no mark is another book")
    XCTAssertTrue(library.exists("Other Book"))
    XCTAssertTrue(library.exists("Other Account"))
  }

  func testAMarkedFolderTheLibraryDoesntListIsRemovedToo() async throws {
    try library.placeCopy(at: "Aliens Stole My Body", mark: mark)
    libraryService.getSimpleItemWithClosure = { _ in nil }
    scriptOnLoan()

    try await returnBook()

    XCTAssertFalse(library.exists("Aliens Stole My Body"))
    XCTAssertFalse(libraryService.deleteModeCalled)
    XCTAssertEqual(returnsSent, 1)
  }

  func testReturnIsRefusedWhileTheImportHasTheBook() async throws {
    let importing = await startDownloadHeldAtTheImport()

    do {
      try await returnBook()
      XCTFail("returned while the import had it")
    } catch {
      XCTAssertEqual(error as? DAISYOnlineLoans.Refusal, .stillBeingAdded)
    }

    XCTAssertFalse(transport.operations.contains(.getContentList), "nothing is asked")
    importing.open()
    await downloads.finished(accountID: "account", bookID: book.id)
  }

  /// One return at a time: the Return and the delete of its last copy can't both send it
  func testReturnAndADeleteOfTheSameBookSendOneReturn() async throws {
    scriptOnLoan()
    let giving = TestGate()
    transport.hold(.returnContent, at: giving)
    let returning = Task { try await returnBook() }
    let onItsWay = await giving.waiter()
    XCTAssertTrue(onItsWay, "the return never reached the library")

    await loans.returnAfterDelete([mark.source])
    giving.open()
    try await returning.value

    XCTAssertEqual(returnsSent, 1)
    XCTAssertTrue(failures.isEmpty)
  }
}
