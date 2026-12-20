//
//  HummingbirdLoanExpiryScannerTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import XCTest

final class HummingbirdLoanExpiryScannerTests: HummingbirdLibraryTestCase {
  private var http: HummingbirdHTTPStub!
  private var service: HummingbirdConnectionService!
  private var player: PlayerManagerProtocolMock!
  private var sync: SyncServiceProtocolMock!
  private let now = Date(timeIntervalSince1970: 1_793_534_400)

  override func setUp() {
    super.setUp()
    let keychain = KeychainServiceMock()
    try? keychain.set(
      [HummingbirdFixtures.account(id: "home", userName: "a", password: "1")],
      key: .hummingbirdConnection
    )
    http = HummingbirdHTTPStub()
    service = HummingbirdConnectionService(keychainService: keychain, httpClient: http, defaults: defaults)
    service.setup()
    player = PlayerManagerProtocolMock()
    sync = SyncServiceProtocolMock()
  }

  override func tearDown() {
    sync = nil
    player = nil
    service = nil
    http = nil
    super.tearDown()
  }

  private func makeScanner() -> HummingbirdLoanExpiryScanner {
    let now = self.now
    return HummingbirdLoanExpiryScanner(
      connectionService: service,
      sourceStore: store,
      libraryService: libraryService,
      playerManager: player,
      syncService: sync,
      now: { now }
    )
  }

  private func playable(_ relativePath: String) -> PlayableItem {
    PlayableItem(
      title: relativePath,
      author: "author",
      chapters: [
        PlayableChapter(
          title: relativePath,
          author: "author",
          start: 0,
          duration: 100,
          relativePath: relativePath,
          remoteURL: nil,
          externalURL: nil,
          index: 0
        )
      ],
      currentTime: 0,
      duration: 100,
      relativePath: relativePath,
      uuid: relativePath,
      parentFolder: nil,
      percentCompleted: 0,
      lastPlayDate: nil,
      isFinished: false,
      isBoundBook: false
    )
  }

  // A deleted book's managed object reads nil, so the tests keep its path from before the scan

  func testAnExpiredLoanIsReturnedThenDeleted() async throws {
    let path: String = rootBook("expired").relativePath
    store.setSource(loan("77", due: now.addingTimeInterval(-60)), for: path)
    let removed = expectation(forNotification: .libraryItemsRemoved, object: nil)

    await makeScanner().scan()

    XCTAssertEqual(http.requests.map { $0.url?.path }, ["/protocols/hummingbird/v1/bookshelf/remove/77"])
    XCTAssertNil(libraryService.getSimpleItem(with: path))
    XCTAssertNil(store.source(for: path))
    XCTAssertEqual(sync.scheduleDeleteModeReceivedArguments?.items.map(\.relativePath), [path])
    XCTAssertEqual(sync.scheduleDeleteModeReceivedArguments?.mode, .deep)
    XCTAssertFalse(player.stopCalled)
    await fulfillment(of: [removed], timeout: 1)
  }

  /// A book that's playing stops before its file goes
  func testTheLoadedBookStopsFirst() async {
    let path: String = rootBook("playing").relativePath
    store.setSource(loan("77", due: now.addingTimeInterval(-60)), for: path)
    player.currentItem = playable(path)

    await makeScanner().scan()

    XCTAssertTrue(player.stopCalled)
    XCTAssertNil(libraryService.getSimpleItem(with: path))
  }

  /// "Folder only" would leave a bound book's audio behind as loose files: the expired book goes with
  /// its parts, and is returned once, though a part carries the loan too (its entry went with the
  /// book's delete before the scan got to it)
  func testAnExpiredBoundBookGoesWithItsParts() async throws {
    _ = try folder("Daisy", books: ["p1", "p2"])
    try libraryService.updateFolder(at: "Daisy", type: .bound)
    store.setSource(
      MediaServerSourceInfo(kind: .hummingbird, connectionId: "home", itemId: "9", dueDate: now.addingTimeInterval(-1), shouldBindFolder: true),
      for: "Daisy"
    )
    store.setSource(loan("9", due: now.addingTimeInterval(-1)), for: "Daisy/p1.txt")

    await makeScanner().scan()

    XCTAssertNil(libraryService.getSimpleItem(with: "Daisy"))
    XCTAssertNil(libraryService.getSimpleItem(with: "p1.txt"))
    XCTAssertNil(libraryService.getSimpleItem(with: "Daisy/p1.txt"))
    XCTAssertNil(store.source(for: "Daisy/p1.txt"))
    XCTAssertEqual(http.requests.map { $0.url?.lastPathComponent }, ["9"])
  }

  /// The return failing doesn't keep the expired copy playing; a delete failing keeps the entry, so
  /// the next scan tries again
  func testAFailedDeleteIsTriedAgainNextTime() async throws {
    let path: String = rootBook("stuck").relativePath
    store.setSource(loan("77", due: now.addingTimeInterval(-60)), for: path)
    lock(path)
    http.replies = [.init(status: 500, body: "")]

    await makeScanner().scan()

    XCTAssertNotNil(libraryService.getSimpleItem(with: path))
    XCTAssertEqual(store.source(for: path), loan("77", due: now.addingTimeInterval(-60)))
    XCTAssertFalse(sync.scheduleDeleteModeCalled)
    XCTAssertEqual(http.requests.count, 1)
  }

  /// NNELS has no loan periods, and a loan that hasn't run out stays
  func testBooksWithoutAPassedDueDateStay() async {
    let open = rootBook("open")
    let later = rootBook("later")
    let other = rootBook("other-server")
    store.setSource(loan("1"), for: open.relativePath)
    store.setSource(loan("2", due: now.addingTimeInterval(60)), for: later.relativePath)
    store.setSource(
      MediaServerSourceInfo(kind: .audiobookshelf, connectionId: "abs", itemId: "li", dueDate: now.addingTimeInterval(-60)),
      for: other.relativePath
    )

    await makeScanner().scan()

    XCTAssertTrue(http.requests.isEmpty)
    XCTAssertNotNil(libraryService.getSimpleItem(with: open.relativePath))
    XCTAssertNotNil(libraryService.getSimpleItem(with: later.relativePath))
    XCTAssertNotNil(libraryService.getSimpleItem(with: other.relativePath))
  }

  /// An entry whose book is already gone is returned and dropped; nothing else is deleted
  func testAnEntryWithoutItsBookIsDropped() async {
    let bystander = rootBook("bystander")
    store.setSource(loan("3", due: now.addingTimeInterval(-60)), for: "vanished.mp3")

    await makeScanner().scan()

    XCTAssertNil(store.source(for: "vanished.mp3"))
    XCTAssertEqual(http.requests.map { $0.url?.lastPathComponent }, ["3"])
    XCTAssertFalse(sync.scheduleDeleteModeCalled)
    XCTAssertNotNil(libraryService.getSimpleItem(with: bystander.relativePath))
  }

  /// A book borrowed again and downloaded again: the expired copy goes, but returning it would end
  /// the new loan too (a return is by book), so the server isn't told
  func testAnExpiredCopyOfABookStillOnLoanIsDeletedWithoutAReturn() async {
    let oldPath: String = rootBook("old-copy").relativePath
    let newPath: String = rootBook("new-copy").relativePath
    store.setSource(loan("77", due: now.addingTimeInterval(-60)), for: oldPath)
    store.setSource(loan("77", due: now.addingTimeInterval(86_400 * 14)), for: newPath)

    await makeScanner().scan()

    XCTAssertTrue(http.requests.isEmpty)
    XCTAssertNil(libraryService.getSimpleItem(with: oldPath))
    XCTAssertNotNil(libraryService.getSimpleItem(with: newPath))
    XCTAssertEqual(store.source(for: newPath), loan("77", due: now.addingTimeInterval(86_400 * 14)))
  }

  /// A copy saved under a sign-in dropped as a duplicate, when sign-ins moved to the built-in server,
  /// is the same loan as a copy under the sign-in kept in its place
  func testACopyUnderADroppedSignInStillKeepsTheLoan() async {
    defaults.set(["dropped": "home"], forKey: HummingbirdBuiltInServerMove.aliasesDefaultsKey)
    let oldPath: String = rootBook("old-copy").relativePath
    let newPath: String = rootBook("new-copy").relativePath
    store.setSource(loan("77", connection: "dropped", due: now.addingTimeInterval(-60)), for: oldPath)
    store.setSource(loan("77", due: now.addingTimeInterval(86_400 * 14)), for: newPath)

    await makeScanner().scan()

    XCTAssertTrue(http.requests.isEmpty, "returned a loan another copy still holds")
    XCTAssertNotNil(libraryService.getSimpleItem(with: newPath))
  }

  /// The scan waits on the server between choosing a book and deleting it. If, meanwhile, the book
  /// moved and another took its old path, that scan deletes neither: the moved book keeps its entry
  /// and goes on the next scan, from where it is now
  func testABookMovedDuringTheReturnIsLeftForTheNextScan() async throws {
    let keychain = KeychainServiceMock()
    try keychain.set(
      [HummingbirdFixtures.account(id: "home", userName: "a", password: "1")],
      key: .hummingbirdConnection
    )
    let gated = GatedHTTPStub()
    let gatedService = HummingbirdConnectionService(keychainService: keychain, httpClient: gated, defaults: defaults)
    gatedService.setup()
    let now = self.now
    let scanner = HummingbirdLoanExpiryScanner(
      connectionService: gatedService,
      sourceStore: store,
      libraryService: libraryService,
      playerManager: player,
      syncService: sync,
      now: { now }
    )
    let expired = rootBook("expired")
    let expiredPath: String = expired.relativePath
    let expiredUuid: String = expired.uuid
    let entry = loan("77", due: now.addingTimeInterval(-60))
    store.setSource(entry, for: expiredPath)
    let shelf = try StubFactory.folder(dataManager: libraryService.dataManager, title: "Shelf")
    libraryService.getLibraryReference().addToItems(shelf)
    libraryService.dataManager.saveContext()

    let staleScan = Task { await scanner.scan() }
    for _ in 0..<200 where gated.heldCount == 0 {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    XCTAssertEqual(gated.heldCount, 1, "precondition: the return is out")

    try libraryService.moveItems([LibraryItemRef(relativePath: expiredPath, uuid: expiredUuid)], inside: "Shelf")
    let movedPath = "Shelf/" + expiredPath
    let bystanderPath: String = rootBook("expired").relativePath
    XCTAssertEqual(bystanderPath, expiredPath, "precondition: another book now has the old path")
    gated.release()
    await staleScan.value

    XCTAssertNotNil(libraryService.getSimpleItem(with: bystanderPath))
    XCTAssertNotNil(libraryService.getSimpleItem(with: movedPath))
    XCTAssertEqual(store.source(for: movedPath), entry)
    XCTAssertNil(store.source(for: bystanderPath))
    XCTAssertFalse(sync.scheduleDeleteModeCalled)

    await scanner.scan()

    XCTAssertNil(libraryService.getSimpleItem(with: movedPath))
    XCTAssertNil(store.source(for: movedPath))
    XCTAssertNotNil(libraryService.getSimpleItem(with: bystanderPath))
    XCTAssertEqual(sync.scheduleDeleteModeReceivedArguments?.items.map(\.relativePath), [movedPath])
  }
}

/// Holds each request until the test lets it go, so a test can change the library while one is out.
/// `@unchecked Sendable`: its state is behind a lock
final class GatedHTTPStub: IntegrationHTTPClient, @unchecked Sendable {
  private let lock = NSLock()
  private var held = [CheckedContinuation<Void, Never>]()
  private var holds = true

  /// Requests waiting to be let go
  var heldCount: Int { lock.withLock { held.count } }

  func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    if lock.withLock({ holds }) {
      await withCheckedContinuation { continuation in
        lock.withLock { held.append(continuation) }
      }
    }
    return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
  }

  /// Lets every held request answer, and the ones after it answer straight away
  func release() {
    let waiting = lock.withLock {
      holds = false
      let waiting = held
      held = []
      return waiting
    }
    waiting.forEach { $0.resume() }
  }

  func redirectLocation(for request: URLRequest) async throws -> URL {
    throw URLError(.unsupportedURL)
  }
}
