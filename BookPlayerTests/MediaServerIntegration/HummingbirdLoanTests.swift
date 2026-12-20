//
//  HummingbirdLoanTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import XCTest

/// A library with media-server provenance, on a throwaway Core Data store and a suite of defaults
@MainActor
class HummingbirdLibraryTestCase: XCTestCase {
  var suiteName: String!
  var defaults: UserDefaults!
  var store: MediaServerSourceStore!
  var libraryService: LibraryService!
  /// Files made immutable to make a delete fail; made mutable again before cleanup
  private var lockedFiles = [URL]()

  override func setUp() {
    super.setUp()
    DataTestUtils.clearFolderContents(url: DataManager.getProcessedFolderURL())
    suiteName = "\(type(of: self)).\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
    store = MediaServerSourceStore(userDefaults: defaults)
    libraryService = LibraryService()
    libraryService.setup(
      dataManager: DataManager(coreDataStack: CoreDataStack(testPath: "/dev/null")),
      audioMetadataService: AudioMetadataService()
    )
    libraryService.mediaServerSourceStore = store
    _ = libraryService.getLibrary()
  }

  override func tearDown() {
    for url in lockedFiles {
      setImmutable(url, false)
    }
    lockedFiles = []
    DataTestUtils.clearFolderContents(url: DataManager.getProcessedFolderURL())
    defaults.removePersistentDomain(forName: suiteName)
    libraryService = nil
    store = nil
    defaults = nil
    super.tearDown()
  }

  func loan(_ itemId: String, connection: String = "home", due: Date? = nil) -> MediaServerSourceInfo {
    MediaServerSourceInfo(kind: .hummingbird, connectionId: connection, itemId: itemId, dueDate: due)
  }

  func rootBook(_ title: String) -> Book {
    let book = StubFactory.book(dataManager: libraryService.dataManager, title: title, duration: 100)
    libraryService.getLibraryReference().addToItems(book)
    libraryService.dataManager.saveContext()
    return book
  }

  /// A folder at the root holding a book per title
  func folder(_ title: String, books: [String]) throws -> Folder {
    let folder = try StubFactory.folder(dataManager: libraryService.dataManager, title: title)
    libraryService.getLibraryReference().addToItems(folder)
    let made = books.map { rootBook($0) }
    try libraryService.moveItems(
      made.map { LibraryItemRef(relativePath: $0.relativePath, uuid: $0.uuid) },
      inside: folder.relativePath
    )
    return folder
  }

  func simple(_ relativePath: String) throws -> SimpleLibraryItem {
    try XCTUnwrap(libraryService.getSimpleItem(with: relativePath))
  }

  private func setImmutable(_ url: URL, _ immutable: Bool) {
    var url = url
    var values = URLResourceValues()
    values.isUserImmutable = immutable
    try? url.setResourceValues(values)
  }

  /// Makes the item's file refuse to be deleted
  func lock(_ relativePath: String) {
    let url = DataManager.getProcessedFolderURL().appendingPathComponent(relativePath)
    setImmutable(url, true)
    lockedFiles.append(url)
  }
}

// MARK: - What a delete took

/// The two reads around a user's delete: what it could take, then which server items it left no
/// copy of. Identities, not paths: a "folder only" delete moves books, a failed batch keeps some
final class MediaServerDeletionTests: HummingbirdLibraryTestCase {
  private func deleteAndCollect(_ items: [SimpleLibraryItem], mode: DeleteMode) -> (gone: [MediaServerSourceInfo], error: Error?) {
    let snapshot = MediaServerDeletion.snapshot(of: items, mode: mode, store: store)
    var thrown: Error?
    do {
      try libraryService.delete(items, mode: mode)
    } catch {
      thrown = error
    }
    return (MediaServerDeletion.gone(from: snapshot, store: store), thrown)
  }

  /// A plain folder has no entry of its own; its loans are under it
  func testDeletingAFolderReturnsTheLoansInIt() throws {
    _ = try folder("Shelf", books: ["a", "b"])
    store.setSource(loan("1"), for: "Shelf/a.txt")
    store.setSource(loan("2"), for: "Shelf/b.txt")

    let result = deleteAndCollect([try simple("Shelf")], mode: .deep)

    XCTAssertNil(result.error)
    XCTAssertEqual(Set(result.gone.map(\.itemId)), ["1", "2"])
  }

  /// "Delete folder only" keeps the books, moved up with their entries
  func testDeletingOnlyAFolderReturnsNothing() throws {
    _ = try folder("Shelf", books: ["a"])
    store.setSource(loan("1"), for: "Shelf/a.txt")

    let result = deleteAndCollect([try simple("Shelf")], mode: .shallow)

    XCTAssertNil(result.error)
    XCTAssertTrue(result.gone.isEmpty)
    XCTAssertEqual(store.source(for: "a.txt"), loan("1"))
  }

  /// A downloaded DAISY book is a bound folder whose own entry is its provenance: deleted with its
  /// audio it's returned once, however many of its entries name the book. "Folder only" keeps the
  /// audio, so it isn't a return (the delete dialog only offers that for plain folders anyway)
  func testABoundBookIsReturnedOnlyWithItsAudio() throws {
    _ = try folder("Kept", books: ["k1", "k2"])
    try libraryService.updateFolder(at: "Kept", type: .bound)
    store.setSource(MediaServerSourceInfo(kind: .hummingbird, connectionId: "home", itemId: "8", shouldBindFolder: true), for: "Kept")
    _ = try folder("Deleted", books: ["d1", "d2"])
    try libraryService.updateFolder(at: "Deleted", type: .bound)
    store.setSource(MediaServerSourceInfo(kind: .hummingbird, connectionId: "home", itemId: "9", shouldBindFolder: true), for: "Deleted")
    store.setSource(loan("9"), for: "Deleted/d1.txt")

    let shallow = deleteAndCollect([try simple("Kept")], mode: .shallow)
    let deep = deleteAndCollect([try simple("Deleted")], mode: .deep)

    XCTAssertNil(shallow.error)
    XCTAssertTrue(shallow.gone.isEmpty)
    XCTAssertNil(deep.error)
    XCTAssertEqual(deep.gone.map(\.itemId), ["9"])
  }

  /// A delete that fails on its second book has still deleted the first
  func testABatchThatFailsPartwayReturnsWhatItDeleted() throws {
    let first = rootBook("first")
    let second = rootBook("second")
    store.setSource(loan("1"), for: first.relativePath)
    store.setSource(loan("2"), for: second.relativePath)
    lock(second.relativePath)

    let result = deleteAndCollect([try simple(first.relativePath), try simple(second.relativePath)], mode: .deep)

    XCTAssertNotNil(result.error)
    XCTAssertEqual(result.gone.map(\.itemId), ["1"])
  }

  func testAnotherCopyOfTheBookKeepsTheLoan() throws {
    let copy = rootBook("copy")
    let other = rootBook("other-copy")
    store.setSource(loan("5"), for: copy.relativePath)
    store.setSource(loan("5"), for: other.relativePath)

    let result = deleteAndCollect([try simple(copy.relativePath)], mode: .deep)

    XCTAssertTrue(result.gone.isEmpty)
  }

  /// The same number on another server is another book
  func testACopyFromAnotherServerIsAnotherLoan() throws {
    let copy = rootBook("copy")
    let other = rootBook("other-server")
    store.setSource(loan("5"), for: copy.relativePath)
    store.setSource(loan("5", connection: "elsewhere"), for: other.relativePath)

    let result = deleteAndCollect([try simple(copy.relativePath)], mode: .deep)

    XCTAssertEqual(result.gone, [loan("5")])
  }

  func testTheGoneItemsArePostedForWhoeverReturnsThem() throws {
    let book = rootBook("posted")
    store.setSource(loan("6"), for: book.relativePath)
    let items = [try simple(book.relativePath)]
    let snapshot = MediaServerDeletion.snapshot(of: items, mode: .deep, store: store)
    try libraryService.delete(items, mode: .deep)
    let expected = [loan("6")]
    let posted = expectation(forNotification: .mediaServerItemsDeleted, object: nil) { notification in
      (notification.userInfo?[MediaServerDeletion.entriesKey] as? [MediaServerSourceInfo]) == expected
    }

    MediaServerDeletion.postGone(from: snapshot, store: store)

    wait(for: [posted], timeout: 1)
  }

  func testNothingIsPostedWhenNothingWentAway() throws {
    let book = rootBook("plain")
    let items = [try simple(book.relativePath)]
    let snapshot = MediaServerDeletion.snapshot(of: items, mode: .deep, store: store)
    try libraryService.delete(items, mode: .deep)
    let posted = expectation(forNotification: .mediaServerItemsDeleted, object: nil)
    posted.isInverted = true

    MediaServerDeletion.postGone(from: snapshot, store: store)

    wait(for: [posted], timeout: 0.3)
  }
}

// MARK: - Returning loans on delete

@MainActor
final class HummingbirdLoanReturnsTests: XCTestCase {
  private var suiteName: String!
  private var defaults: UserDefaults!
  private var http: HummingbirdHTTPStub!
  private var service: HummingbirdConnectionService!

  override func setUpWithError() throws {
    try super.setUpWithError()
    suiteName = "HummingbirdLoanReturnsTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
    let keychain = KeychainServiceMock()
    try keychain.set(
      [
        HummingbirdFixtures.account(id: "home", userName: "a", password: "1"),
        HummingbirdFixtures.account(id: "other", userName: "b", password: "2"),
      ],
      key: .hummingbirdConnection
    )
    http = HummingbirdHTTPStub()
    service = HummingbirdConnectionService(keychainService: keychain, httpClient: http, defaults: defaults)
    service.setup()
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    service = nil
    http = nil
    defaults = nil
    super.tearDown()
  }

  func testEachHummingbirdBookGoesBackToItsOwnServer() async {
    let returns = HummingbirdLoanReturns(connectionService: service)

    await returns.returnLoans(for: [
      MediaServerSourceInfo(kind: .hummingbird, connectionId: "other", itemId: "88"),
      // A number the Hummingbird server would accept, so only the kind keeps it from being sent
      MediaServerSourceInfo(kind: .audiobookshelf, connectionId: "home", itemId: "55"),
      MediaServerSourceInfo(kind: .hummingbird, connectionId: "gone", itemId: "99"),
      MediaServerSourceInfo(kind: .hummingbird, connectionId: "home", itemId: "77"),
    ])

    XCTAssertEqual(http.requests.map { $0.url?.absoluteString }, [
      HummingbirdFixtures.onTheServer("protocols/hummingbird/v1/bookshelf/remove/88"),
      HummingbirdFixtures.onTheServer("protocols/hummingbird/v1/bookshelf/remove/77"),
    ])
    XCTAssertEqual(http.requests.map { $0.value(forHTTPHeaderField: "Authorization") }, [
      HummingbirdFixtures.basic("b", "2"),
      HummingbirdFixtures.basic("a", "1"),
    ], "each to its own account")
  }

  func testAUserDeleteReachesIt() async throws {
    let returns = HummingbirdLoanReturns(connectionService: service)

    NotificationCenter.default.post(
      name: .mediaServerItemsDeleted,
      object: nil,
      userInfo: [MediaServerDeletion.entriesKey: [MediaServerSourceInfo(kind: .hummingbird, connectionId: "home", itemId: "77")]]
    )
    for _ in 0..<40 where http.requests.isEmpty {
      try await Task.sleep(nanoseconds: 50_000_000)
    }

    XCTAssertEqual(http.requests.map { $0.url?.lastPathComponent }, ["77"])
    withExtendedLifetime(returns) {}
  }
}
