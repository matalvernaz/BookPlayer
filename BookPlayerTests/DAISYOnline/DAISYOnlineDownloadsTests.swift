//
//  DAISYOnlineDownloadsTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import BookPlayerKit
import XCTest

/// DAISY Online downloads from start to the import (fork)
@MainActor
final class DAISYOnlineDownloadsTests: DODPClientTestCase {
  private var fetcher: DAISYOnlineFakeFetcher!
  private var holdingRoot: URL!
  private var downloads: DAISYOnlineDownloads!
  private var handedOff: [(bookFolder: URL, ownedRoot: URL, source: MediaServerSourceInfo)] = []
  /// How the stand-in import ends, once `importGate` (when set) opens
  private var importOutcome = ImportOutcome.broughtIn
  private var importGate: TestGate?
  /// Holds each wait for a library to get a book ready until the test opens it
  private var pauses: TestGate!

  override func setUp() async throws {
    try await super.setUp()
    fetcher = DAISYOnlineFakeFetcher()
    holdingRoot = FileManager.default.temporaryDirectory.appendingPathComponent("DAISYOnlineDownloadsTests-\(UUID().uuidString)")
    // Never waits for real when a library hasn't got a book ready; ends early on a cancel, as the real one does
    let pauses = TestGate()
    self.pauses = pauses
    downloads = DAISYOnlineDownloads(fetcher: fetcher, holdingRoot: holdingRoot, pause: { _ in
      await pauses.wait()
      try Task.checkCancellation()
    })
    handedOff = []
    importOutcome = .broughtIn
    importGate = nil
    downloads.setup { [weak self] bookFolder, ownedRoot, source in
      self?.handedOff.append((bookFolder, ownedRoot, source))
      await self?.importGate?.wait()
      return self?.importOutcome ?? .notBroughtIn
    }
  }

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: holdingRoot)  // A test that failed early made none
    fetcher = nil
    downloads = nil
    pauses = nil
    handedOff = []
    try await super.tearDown()
  }

  /// A DAISY 2.02 book of one audio file: what the import is handed
  private let daisyBook = DODPFixtures.resources([("ncc.html", "text/html", 1), ("01.mp3", "audio/mpeg", 1)])

  private let book = DAISYOnlineBookRef(
    item: DODPContentItem(id: "120086", label: nil, lastModifiedDate: nil),
    isNew: false,
    isOnShelf: true
  )

  private func download() async -> DAISYOnlineDownloads.Phase? {
    downloads.start(book, title: "Aliens Stole My Body", accountID: "account", client: client)
    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), .preparing)
    await downloads.finished(accountID: "account", bookID: book.id)
    return downloads.phase(accountID: "account", bookID: book.id)
  }

  func testAFinishedBookIsHandedToTheImportInAFolderNamedAfterIt() async throws {
    transport.script(.getContentResources, .reply(daisyBook))

    let phase = await download()

    XCTAssertEqual(phase, .added)
    let handed = try XCTUnwrap(handedOff.first)
    XCTAssertEqual(handedOff.count, 1)
    XCTAssertEqual(handed.bookFolder.lastPathComponent, "Aliens Stole My Body")
    XCTAssertEqual(handed.bookFolder.deletingLastPathComponent().standardizedFileURL, handed.ownedRoot.standardizedFileURL)
    XCTAssertEqual(handed.ownedRoot.deletingLastPathComponent().standardizedFileURL, holdingRoot.standardizedFileURL)
    XCTAssertTrue(FileManager.default.fileExists(atPath: handed.bookFolder.appendingPathComponent("01.mp3").path))
    let inBook = try FileManager.default.contentsOfDirectory(atPath: handed.bookFolder.path).sorted()
    XCTAssertEqual(inBook, ["01.mp3", "ncc.html"], "only the book's own files go to the import")
    XCTAssertEqual(handed.source, DAISYOnlineLoanMark(accountID: "account", contentID: book.id).source, "the import marks which loan it came from")
  }

  /// It says it's in the library only once the import has ended with it in
  func testABookIsAddingUntilTheImportEnds() async {
    transport.script(.getContentResources, .reply(daisyBook))
    let importing = TestGate()
    importGate = importing
    downloads.start(book, title: "Aliens Stole My Body", accountID: "account", client: client)
    let handedOver = await importing.waiter()
    XCTAssertTrue(handedOver, "the book never reached the import")

    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), .adding)
    importing.open()
    await downloads.finished(accountID: "account", bookID: book.id)

    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), .added)
  }

  /// The library has said why in its own alert; the book screen offers the download again
  func testABookTheImportDidNotBringInCanBeDownloadedAgain() async {
    transport.script(.getContentResources, .reply(daisyBook))
    importOutcome = .notBroughtIn

    let failed = await download()

    XCTAssertEqual(failed, .failed("daisy_online_not_added".localized))
    importOutcome = .broughtIn
    let again = await download()
    XCTAssertEqual(again, .added)
    XCTAssertEqual(handedOff.count, 2)
  }

  /// The cancel comes while the last file is arriving, and the file arrives anyway
  func testACancelAsTheLastFileLandsHandsNothingToTheImport() async {
    transport.script(.getContentResources, .reply(daisyBook))
    let lastFile = TestGate()
    fetcher.holds = ["01.mp3": lastFile]
    downloads.start(book, title: "Aliens Stole My Body", accountID: "account", client: client)
    let arrived = await lastFile.waiter()
    XCTAssertTrue(arrived, "the last file was never asked for")

    downloads.cancel(accountID: "account", bookID: book.id)
    lastFile.open()
    await downloads.finished(accountID: "account", bookID: book.id)

    XCTAssertTrue(handedOff.isEmpty)
    XCTAssertNil(downloads.phase(accountID: "account", bookID: book.id))
  }

  /// Its account was removed while it ran (`DAISYOnlineService.remove` retires the client)
  func testADownloadForARemovedAccountEndsQuietly() async {
    await client.retire()

    let phase = await download()

    XCTAssertNil(phase)
    XCTAssertTrue(handedOff.isEmpty)
  }

  func testABookTheLibraryHasntGotReadySaysToTryAgainLater() async {
    transport.script(.issueContent, .reply(DODPFixtures.result(.issueContent, "false")))
    pauses.open()

    let phase = await download()

    XCTAssertEqual(phase, .failed("daisy_online_error_not_ready".localized))
    XCTAssertTrue(handedOff.isEmpty)
  }

  func testWhileTheLibraryGetsABookReadyTheScreenSaysSoAndCancelEndsIt() async {
    transport.script(.issueContent, .reply(DODPFixtures.result(.issueContent, "false")))
    downloads.start(book, title: "Aliens Stole My Body", accountID: "account", client: client)
    let waiting = await pauses.waiter()
    XCTAssertTrue(waiting, "the download never waited")

    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), .waitingForLibrary)
    downloads.cancel(accountID: "account", bookID: book.id)
    pauses.open()
    await downloads.finished(accountID: "account", bookID: book.id)

    XCTAssertNil(downloads.phase(accountID: "account", bookID: book.id))
    XCTAssertTrue(handedOff.isEmpty)
    XCTAssertEqual(transport.sent(.issueContent).count, 1, "nothing asked after the cancel")
  }

  func testATextOnlyBookIsRefusedInWords() async {
    transport.script(.getContentResources, .reply(DODPFixtures.resources([("ncc.html", "text/html", 1)])))

    let phase = await download()

    XCTAssertEqual(phase, .failed("hummingbird_no_audio".localized))
    XCTAssertTrue(handedOff.isEmpty)
    XCTAssertTrue(fetcher.sent.isEmpty, "nothing downloads")
  }

  func testAProtectedBookIsRefusedInWords() async {
    transport.script(
      .getContentResources,
      .reply(DODPFixtures.resources([("01.mp3", "audio/mpeg", 1), ("key.xml", "application/x-pdtb+xml", 1)]))
    )

    let phase = await download()

    XCTAssertEqual(phase, .failed("daisy_online_error_protected".localized))
    XCTAssertTrue(handedOff.isEmpty)
  }

  func testAFailedDownloadCanBeStartedAgain() async {
    transport.script(.getContentResources, .reply(daisyBook))
    fetcher.fails = ["01.mp3": URLError(.notConnectedToInternet)]
    let failed = await download()
    XCTAssertEqual(failed, .failed(URLError(.notConnectedToInternet).localizedDescription))

    fetcher.fails = [:]
    let again = await download()

    XCTAssertEqual(again, .added)
    XCTAssertEqual(handedOff.count, 1)
  }

  // MARK: - Returns

  /// Brought in as loose audio, nothing would tie them to the loan: deleting them couldn't return it
  func testFilesWithNoDAISYBookNeverReachTheImport() async {
    transport.script(.getContentResources, .reply(DODPFixtures.resources([("01.mp3", "audio/mpeg", 1)])))

    let phase = await download()

    XCTAssertEqual(phase, .failed("daisy_online_error_not_daisy".localized))
    XCTAssertTrue(handedOff.isEmpty)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: holdingRoot.path), [], "its files are removed")
  }

  func testABookBeingReturnedDoesntStartDownloading() async {
    transport.script(.getContentResources, .reply(daisyBook))
    XCTAssertTrue(downloads.holdForReturn(accountID: "account", bookID: book.id))
    XCTAssertFalse(downloads.holdForReturn(accountID: "account", bookID: book.id), "one return at a time")

    downloads.start(book, title: "Aliens Stole My Body", accountID: "account", client: client)

    XCTAssertNil(downloads.phase(accountID: "account", bookID: book.id))
    XCTAssertFalse(downloads.isRunning(accountID: "account", bookID: book.id))
    downloads.releaseFromReturn(accountID: "account", bookID: book.id)
    let phase = await download()
    XCTAssertEqual(phase, .added, "released, it downloads again")
  }

  func testDiscardForgetsTheBooksPhaseAndWaitingFiles() async throws {
    transport.script(.getContentResources, .reply(daisyBook))
    fetcher.fails = ["01.mp3": URLError(.notConnectedToInternet)]
    _ = await download()
    XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: holdingRoot.path).isEmpty, "a failed download keeps what it has")

    try downloads.discard(accountID: "account", bookID: book.id)

    XCTAssertNil(downloads.phase(accountID: "account", bookID: book.id))
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: holdingRoot.path), [])
  }

  /// DODP wants a book's files gone before it's returned: a return waits on this
  func testDiscardThatCantRemoveTheFilesSaysSoAndKeepsThePhase() async throws {
    transport.script(.getContentResources, .reply(daisyBook))
    fetcher.fails = ["01.mp3": URLError(.notConnectedToInternet)]
    let failed = await download()
    let locked = try ReadOnlyFolder(holdingRoot)
    defer { locked.restore() }

    XCTAssertThrowsError(try downloads.discard(accountID: "account", bookID: book.id))

    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), failed)
  }

  func testDiscardLeavesARunningDownloadAlone() async {
    transport.script(.getContentResources, .reply(daisyBook))
    let importing = TestGate()
    importGate = importing
    downloads.start(book, title: "Aliens Stole My Body", accountID: "account", client: client)
    let handedOver = await importing.waiter()
    XCTAssertTrue(handedOver, "the book never reached the import")

    XCTAssertThrowsError(try downloads.discard(accountID: "account", bookID: book.id)) { error in
      XCTAssertTrue(error is DAISYOnlineDownloads.StillRunning)
    }

    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), .adding)
    importing.open()
    await downloads.finished(accountID: "account", bookID: book.id)
    XCTAssertEqual(downloads.phase(accountID: "account", bookID: book.id), .added)
  }
}
