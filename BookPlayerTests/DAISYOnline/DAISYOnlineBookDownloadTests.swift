//
//  DAISYOnlineBookDownloadTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// Downloading one DAISY Online book into a folder (fork)
@MainActor
final class DAISYOnlineBookDownloadTests: DODPClientTestCase {
  private var fetcher: DAISYOnlineFakeFetcher!
  private var folder: URL!
  /// Where files wait until whole, outside the book's folder as in the app
  private var staging: URL!
  /// Records the pauses the download asks for, so none is waited for real
  private var clock: TestClock!

  override func setUp() async throws {
    try await super.setUp()
    fetcher = DAISYOnlineFakeFetcher()
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("DAISYOnlineBookDownloadTests-\(UUID().uuidString)")
    staging = folder.appendingPathExtension("staging")
    clock = TestClock()
  }

  override func tearDown() async throws {
    for made in [folder, staging].compactMap({ $0 }) {
      try? FileManager.default.removeItem(at: made)  // A test that failed early made none
    }
    fetcher = nil
    folder = nil
    staging = nil
    clock = nil
    try await super.tearDown()
  }

  private let files: [(localURI: String, mimeType: String, size: Int)] = [
    ("ncc.html", "text/html", 3),
    ("audio/01.mp3", "audio/mpeg", 5),
  ]

  private func book(isNew: Bool = false) -> DAISYOnlineBookRef {
    DAISYOnlineBookRef(item: DODPContentItem(id: "book-1", label: nil, lastModifiedDate: nil), isNew: isNew, isOnShelf: true)
  }

  private func size(_ path: String) -> Int? {
    (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(path).path))?[.size] as? Int
  }

  /// Every step the download reported, while it lasted
  private var steps: [DAISYOnlineBookDownload.Step] = []

  /// Downloads `book`, returning the files done of how many at each step
  private func run(_ book: DAISYOnlineBookRef) async throws -> [[Int]] {
    steps = []
    let download = DAISYOnlineBookDownload(client: client, fetcher: fetcher, pause: { [clock] in clock!.wait($0) })
    try await download.run(book, into: folder, staging: staging) { [weak self] step in
      self?.steps.append(step)
    }
    return steps.compactMap { step in
      guard case .files(let done, let total) = step else {
        return nil
      }
      return [done, total]
    }
  }

  func testEveryFileLandsInItsPlaceInTheBook() async throws {
    transport.script(.getContentResources, .reply(DODPFixtures.resources(files)))
    fetcher.sizes = ["ncc.html": 3, "01.mp3": 5]

    let progress = try await run(book())

    XCTAssertEqual(size("ncc.html"), 3)
    XCTAssertEqual(size("audio/01.mp3"), 5)
    XCTAssertEqual(progress, [[0, 2], [1, 2], [2, 2]])
  }

  /// CELA drops a lent book's files hours after the borrow and builds them again when it's issued, so a
  /// book already on the bookshelf is issued too
  func testABookOnTheBookshelfIsIssuedBeforeItsFilesAreAskedFor() async throws {
    transport.script(.getContentResources, .reply(DODPFixtures.resources(files)))
    fetcher.sizes = ["ncc.html": 3, "01.mp3": 5]

    _ = try await run(book())

    let operations = transport.operations
    let issue = try XCTUnwrap(operations.firstIndex(of: .issueContent))
    let resources = try XCTUnwrap(operations.firstIndex(of: .getContentResources))
    XCTAssertLessThan(issue, resources)
    XCTAssertEqual(transport.sent(.issueContent).count, 1)
    XCTAssertEqual(clock.waits, [])
    XCTAssertFalse(steps.contains(.waitingForLibrary))
  }

  /// CELA said no to a book it was building the files of again, and yes a few minutes later
  func testABookOnTheBookshelfNotReadyIsWaitedFor() async throws {
    transport.script(.issueContent, Self.notIssued, Self.notIssued, .reply(DODPFixtures.result(.issueContent, "true")))
    transport.script(.getContentResources, .reply(DODPFixtures.resources(files)))
    fetcher.sizes = ["ncc.html": 3, "01.mp3": 5]

    _ = try await run(book())

    XCTAssertEqual(size("audio/01.mp3"), 5)
    XCTAssertEqual(transport.sent(.issueContent).count, 3)
    XCTAssertEqual(clock.waits, [30_000_000_000, 30_000_000_000])
    XCTAssertEqual(steps.first, .waitingForLibrary, "the reader hears the library is getting it ready")
    XCTAssertEqual(steps.filter { $0 == .waitingForLibrary }.count, 1, "said once, not on every ask")
  }

  /// CELA said yes to the issue with the files still being built, and listed them minutes later
  func testFilesTheLibraryHasntBuiltYetAreWaitedFor() async throws {
    // The client starts its session again once on this fault before it gives up, so two per ask
    transport.script(
      .getContentResources,
      .fault(.invalidOperation),
      .fault(.invalidOperation),
      .reply(DODPFixtures.resources(files))
    )
    fetcher.sizes = ["ncc.html": 3, "01.mp3": 5]

    _ = try await run(book(isNew: true))

    XCTAssertEqual(size("audio/01.mp3"), 5)
    XCTAssertEqual(clock.waits, [30_000_000_000])
    XCTAssertEqual(steps.first, .waitingForLibrary)
    XCTAssertEqual(transport.sent(.issueContent).count, 1, "issued once, not again while the files are built")
  }

  func testFilesNeverBuiltSaySo() async throws {
    transport.script(.getContentResources, .fault(.invalidOperation))

    let error = await downloadError(book())

    XCTAssertEqual(error as? DAISYOnlineBookDownload.Failure, .notReady)
    XCTAssertEqual(clock.waits.count, DAISYOnlineBookDownload.notReadyAsks, "not asked for ever")
  }

  func testABookOnTheBookshelfNeverReadySaysSo() async throws {
    transport.script(.issueContent, Self.notIssued)

    let error = await downloadError(book())

    XCTAssertEqual(error as? DAISYOnlineBookDownload.Failure, .notReady)
    XCTAssertEqual(transport.sent(.issueContent).count, 1 + DAISYOnlineBookDownload.notReadyAsks, "not asked for ever")
    XCTAssertEqual(clock.waits.count, DAISYOnlineBookDownload.notReadyAsks)
    XCTAssertTrue(transport.sent(.getContentResources).isEmpty)
  }

  func testCancellingWhileTheLibraryGetsABookReadyEndsTheWait() async throws {
    transport.script(.issueContent, Self.notIssued)
    let pausing = TestGate()
    let download = DAISYOnlineBookDownload(client: client, fetcher: fetcher, pause: { _ in
      await pausing.wait()
      try Task.checkCancellation()
    })
    let shelfBook = book()
    let running = Task { [folder, staging] in
      try await download.run(shelfBook, into: folder!, staging: staging!) { _ in }
    }
    let paused = await pausing.waiter()
    XCTAssertTrue(paused, "the download never waited")

    running.cancel()
    pausing.open()

    do {
      try await running.value
      XCTFail("expected the cancel to end the download")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    XCTAssertEqual(transport.sent(.issueContent).count, 1, "nothing asked after the cancel")
  }

  /// Refused from the "new" list, a book wasn't lent: asking again can't change that
  func testABookFromTheNewListThatIsntIssuedSaysSo() async throws {
    transport.script(.issueContent, Self.notIssued)

    let error = await downloadError(book(isNew: true))

    XCTAssertEqual(error as? DODPError, .refused(.issueContent))
    XCTAssertEqual(transport.sent(.issueContent).count, 1)
    XCTAssertEqual(clock.waits, [])
  }

  private static let notIssued = DODPFakeTransport.Answer.reply(DODPFixtures.result(.issueContent, "false"))

  /// What downloading `book` fails with
  private func downloadError(_ book: DAISYOnlineBookRef, file: StaticString = #filePath, line: UInt = #line) async -> Error? {
    do {
      _ = try await run(book)
      XCTFail("expected the download to fail", file: file, line: line)
      return nil
    } catch {
      return error
    }
  }

  func testAFileOfTheWrongSizeIsThrownAway() async throws {
    transport.script(.getContentResources, .reply(DODPFixtures.resources(files)))
    fetcher.sizes = ["ncc.html": 3, "01.mp3": 4]

    do {
      _ = try await run(book())
      XCTFail("expected the short file to fail the download")
    } catch {
      XCTAssertEqual(error as? DAISYOnlineBookDownload.Failure, .incomplete)
    }
    XCTAssertNil(size("audio/01.mp3"))
    let left = (try? FileManager.default.contentsOfDirectory(atPath: staging.path)) ?? []  // Nil when never made
    XCTAssertEqual(left, [], "nothing half done is kept")
  }

  /// A file is staged outside the book, so a book's own file with a name like a staging one is kept
  func testABooksFileNamedLikeAnotherWhileItDownloadsIsKept() async throws {
    transport.script(
      .getContentResources,
      .reply(DODPFixtures.resources([("audio/01.mp3.part", "audio/mpeg", 2), ("audio/01.mp3", "audio/mpeg", 5)]))
    )
    fetcher.sizes = ["01.mp3.part": 2, "01.mp3": 5]

    _ = try await run(book())

    XCTAssertEqual(size("audio/01.mp3.part"), 2)
    XCTAssertEqual(size("audio/01.mp3"), 5)
  }

  func testADownloadStartedAgainKeepsTheFilesItHas() async throws {
    transport.script(.getContentResources, .reply(DODPFixtures.resources(files)))
    fetcher.sizes = ["ncc.html": 3, "01.mp3": 5]
    fetcher.fails = ["01.mp3": URLError(.networkConnectionLost)]
    do {
      _ = try await run(book())
      XCTFail("expected the lost connection to fail the download")
    } catch {
      XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost)
    }

    fetcher.fails = [:]
    _ = try await run(book())

    XCTAssertEqual(fetcher.sent.map { $0.url?.lastPathComponent }, ["ncc.html", "01.mp3", "01.mp3"])
    XCTAssertEqual(size("audio/01.mp3"), 5)
  }

  func testTheLibrarysCookieGoesOnlyToItsOwnAddress() async throws {
    let own = DODPFixtures.serviceURL.deletingLastPathComponent().appendingPathComponent("files/ncc.html")
    let data = Data(
      String(decoding: DODPFixtures.resources(files), as: UTF8.self)
        .replacingOccurrences(of: "https://files.example.org/c/1/ncc.html", with: own.absoluteString)
        .utf8
    )
    transport.script(.getContentResources, .reply(data))
    fetcher.sizes = ["ncc.html": 3, "01.mp3": 5]

    _ = try await run(book())

    let cookies = fetcher.sent.map { $0.value(forHTTPHeaderField: "Cookie") }
    XCTAssertEqual(fetcher.sent.first?.url, own)
    XCTAssertEqual(cookies, ["PHPSESSID=s1", nil])
  }
}
