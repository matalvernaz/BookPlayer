//
//  HummingbirdBuiltInServerTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import XCTest

/// The one built-in Hummingbird server (fork): sign-ins saved at an address the reader typed move to it at
/// launch, and its refusals come back in words that say what to do
@MainActor
final class HummingbirdBuiltInServerTests: XCTestCase {
  private var suiteName: String!
  private var defaults: UserDefaults!
  private var keychain: KeychainServiceMock!
  private var http: HummingbirdHTTPStub!

  override func setUp() {
    super.setUp()
    suiteName = "HummingbirdBuiltInServerTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
    keychain = KeychainServiceMock()
    http = HummingbirdHTTPStub()
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    http = nil
    keychain = nil
    defaults = nil
    super.tearDown()
  }

  /// A launch with `saved` in the Keychain and `active` chosen
  private func launch(saved: [HummingbirdConnectionData], active: String? = nil) throws -> HummingbirdConnectionService {
    try HummingbirdFixtures.save(saved, active: active, keychain: keychain, defaults: defaults)
    let service = HummingbirdConnectionService(keychainService: keychain, httpClient: http, defaults: defaults)
    service.setup()
    return service
  }

  /// A sign-in an older build saved at an address the reader typed
  private func typedIn(id: String, userName: String, host: String) -> HummingbirdConnectionData {
    HummingbirdConnectionData(
      id: id,
      url: URL(string: "https://\(host)")!,
      serverName: host,
      userName: userName,
      password: "pw-\(id)",
      customHeaders: ["CF-Access-Client-Secret": "secret-\(id)"]
    )
  }

  // MARK: - Moving saved sign-ins

  func testASignInAtATypedAddressMovesWithItsIdNameAndPassword() throws {
    let service = try launch(saved: [typedIn(id: "a", userName: "reader", host: "hb.example.com")], active: "a")

    let moved = try XCTUnwrap(service.connections.first)
    XCTAssertEqual(service.connections.count, 1)
    XCTAssertEqual(moved.id, "a")
    XCTAssertEqual(moved.userName, "reader")
    XCTAssertEqual(moved.password, "pw-a")
    XCTAssertEqual(moved.url, HummingbirdServer.url)
    XCTAssertEqual(moved.serverName, HummingbirdServer.libraryName)
    XCTAssertEqual(moved.customHeaders, [:], "the old proxy's secret never goes to the built-in server")
    XCTAssertEqual(service.connection?.id, "a")
  }

  /// The reader's own choice stays active through the whole move, not only once it's done: a move
  /// stopped part-way through can't leave another account active
  func testTheActiveSignInIsNeverChangedDuringTheMove() throws {
    let watcher = DefaultsChangeWatcher(key: HummingbirdFixtures.activeConnectionDefaultsKey, in: defaults)
    defer { watcher.stop() }
    try HummingbirdFixtures.save(
      [
        typedIn(id: "a", userName: "reader", host: "hb.example.com"),
        typedIn(id: "b", userName: "second", host: "other.example.com"),
        typedIn(id: "c", userName: "third", host: "other.example.com"),
      ],
      active: "b",
      keychain: keychain,
      defaults: defaults
    )
    watcher.start()

    let service = HummingbirdConnectionService(keychainService: keychain, httpClient: http, defaults: defaults)
    service.setup()

    XCTAssertEqual(service.connection?.id, "b")
    XCTAssertTrue(watcher.values.allSatisfy { $0 == "b" }, "\(watcher.values)")
  }

  func testTheActiveSignInStaysActive() throws {
    let service = try launch(
      saved: [
        typedIn(id: "a", userName: "reader", host: "hb.example.com"),
        typedIn(id: "b", userName: "second", host: "other.example.com"),
      ],
      active: "a"
    )

    XCTAssertEqual(Set(service.connections.map(\.id)), ["a", "b"])
    XCTAssertEqual(service.connection?.id, "a")
  }

  /// One NNELS name saved at two servers is one account on the built-in one: the active row is kept
  func testOneNameAtTwoAddressesKeepsTheActiveOne() throws {
    let service = try launch(
      saved: [
        typedIn(id: "a", userName: "reader", host: "hb.example.com"),
        typedIn(id: "b", userName: "reader", host: "other.example.com"),
      ],
      active: "b"
    )

    XCTAssertEqual(service.connections.map(\.id), ["b"])
    XCTAssertEqual(service.connection?.password, "pw-b")
  }

  /// A book saved under the dropped row still reaches the account: its progress goes to the row kept
  func testABookFromADroppedDuplicateStillReachesTheAccount() async throws {
    let service = try launch(
      saved: [
        typedIn(id: "a", userName: "reader", host: "hb.example.com"),
        typedIn(id: "b", userName: "reader", host: "other.example.com"),
      ],
      active: "b"
    )
    http.replies = [HummingbirdHTTPStub.Reply(status: 200, body: "{}")]

    try await service.reportBookmark(HummingbirdBookmark(currentTime: 42, duration: 600, isFinished: false), bookId: "7", connectionId: "a")

    let sent = try XCTUnwrap(http.requests.first)
    XCTAssertTrue(sent.url?.absoluteString.hasPrefix(HummingbirdServer.url.absoluteString) ?? false)
    XCTAssertEqual(sent.value(forHTTPHeaderField: "Authorization"), HummingbirdFixtures.basic("reader", "pw-b"))
  }

  /// A move cut off after saving its aliases but before removing the rows they name: the next launch
  /// makes the same choice, and the books under the dropped row still reach the account
  func testAMoveCutOffHalfWayFinishesAtTheNextLaunch() throws {
    defaults.set(["a": "b"], forKey: HummingbirdBuiltInServerMove.aliasesDefaultsKey)
    let service = try launch(
      saved: [
        typedIn(id: "a", userName: "reader", host: "hb.example.com"),
        typedIn(id: "b", userName: "reader", host: "other.example.com"),
      ],
      active: "b"
    )

    XCTAssertEqual(service.connections.map(\.id), ["b"])
    XCTAssertEqual(service.currentConnectionID(for: "a"), "b")
  }

  /// A row an earlier move kept, dropped now in favour of another: the books under the row the earlier
  /// move dropped follow it to the one kept now
  func testAnEarlierAliasFollowsItsRowWhenThatRowIsDropped() throws {
    defaults.set(["x": "a"], forKey: HummingbirdBuiltInServerMove.aliasesDefaultsKey)
    let service = try launch(
      saved: [
        typedIn(id: "a", userName: "reader", host: "hb.example.com"),
        typedIn(id: "b", userName: "reader", host: "other.example.com"),
      ],
      active: "b"
    )

    XCTAssertEqual(service.currentConnectionID(for: "x"), "b")
    XCTAssertEqual(service.currentConnectionID(for: "a"), "b")
  }

  /// With the active row another account, the first saved of the pair is kept
  func testOneNameAtTwoAddressesKeepsTheFirstWhenNeitherIsActive() throws {
    let service = try launch(
      saved: [
        typedIn(id: "a", userName: "reader", host: "hb.example.com"),
        typedIn(id: "b", userName: "reader", host: "other.example.com"),
        typedIn(id: "c", userName: "second", host: "other.example.com"),
      ],
      active: "c"
    )

    XCTAssertEqual(Set(service.connections.map(\.id)), ["a", "c"])
    XCTAssertEqual(service.connection?.id, "c")
  }

  /// A row already on the built-in server and a moved one with the same name: still one account
  func testAMovedNameAlreadyOnTheBuiltInServerIsNotSavedTwice() throws {
    let service = try launch(
      saved: [
        HummingbirdFixtures.account(id: "new", userName: "reader", password: "pw-new"),
        typedIn(id: "old", userName: "reader", host: "hb.example.com"),
      ],
      active: "new"
    )

    XCTAssertEqual(service.connections.map(\.id), ["new"])
    XCTAssertEqual(service.connection?.password, "pw-new")
  }

  /// A launch with nothing to move writes nothing: the Keychain keeps exactly what was there
  func testASignInAlreadyOnTheBuiltInServerIsLeftAsItIs() throws {
    let saved = HummingbirdFixtures.account(id: "home", userName: "reader", password: "pw")
    try HummingbirdFixtures.save([saved], active: "home", keychain: keychain, defaults: defaults)
    let before = keychain.entries[.hummingbirdConnection]

    let service = HummingbirdConnectionService(keychainService: keychain, httpClient: http, defaults: defaults)
    service.setup()

    XCTAssertEqual(service.connections, [saved])
    XCTAssertEqual(keychain.entries[.hummingbirdConnection], before)
  }

  // MARK: - Refusals in words

  private func refusal(_ status: Int, retryAfter: String? = nil) -> HummingbirdSignInError {
    let response = HTTPURLResponse(
      url: HummingbirdServer.url,
      statusCode: status,
      httpVersion: nil,
      headerFields: retryAfter.map { ["Retry-After": $0] } ?? [:]
    )!
    return HummingbirdSignInError(response: response)
  }

  func testEachRefusalIsToldApart() {
    XCTAssertEqual(refusal(401), .wrongNameOrPassword)
    XCTAssertEqual(refusal(429, retryAfter: "120"), .tooManyTries(waitSeconds: 120))
    XCTAssertEqual(refusal(503), .serverBusy)
    XCTAssertEqual(refusal(504), .libraryUnreachable)
    XCTAssertEqual(refusal(500), .unexpected(code: 500))
  }

  /// NNELS being down must not read as a wrong card number or PIN
  func testNNELSNotAnsweringIsNotSaidAsAWrongPIN() {
    XCTAssertNotEqual(
      HummingbirdSignInError.libraryUnreachable.errorDescription,
      HummingbirdSignInError.wrongNameOrPassword.errorDescription
    )
  }

  /// A broken or missing Retry-After can't tell the reader to wait no time, or a year
  func testTheWaitIsKeptSensible() {
    XCTAssertEqual(refusal(429, retryAfter: "0"), .tooManyTries(waitSeconds: 1))
    XCTAssertEqual(refusal(429, retryAfter: "-30"), .tooManyTries(waitSeconds: 1))
    XCTAssertEqual(refusal(429, retryAfter: "99999999"), .tooManyTries(waitSeconds: HummingbirdSignInError.longestWaitSeconds))
    XCTAssertEqual(refusal(429, retryAfter: "soon"), .tooManyTries(waitSeconds: HummingbirdSignInError.defaultWaitSeconds))
    XCTAssertEqual(refusal(429), .tooManyTries(waitSeconds: HummingbirdSignInError.defaultWaitSeconds))
  }

  /// Minutes are rounded up, so the reader never comes back too soon; under a minute stays in seconds
  func testTheWaitIsSaidInWholeUnitsRoundedUp() {
    XCTAssertEqual(HummingbirdSignInError.spokenWait(61), HummingbirdSignInError.spokenWait(120))
    XCTAssertNotEqual(HummingbirdSignInError.spokenWait(60), HummingbirdSignInError.spokenWait(61))
    XCTAssertNotEqual(HummingbirdSignInError.spokenWait(30), HummingbirdSignInError.spokenWait(60))
    XCTAssertTrue(HummingbirdSignInError.spokenWait(30).contains("30"))
    XCTAssertTrue(HummingbirdSignInError.spokenWait(900).contains("15"))
  }

  func testATooManyTriesSignInSavesNothingAndSaysHowLong() async throws {
    let service = try launch(saved: [])
    http.replies = [.init(status: 429, body: "", headers: ["Retry-After": "300"])]

    do {
      try await service.signIn(username: "reader", password: "pw")
      XCTFail("signed in on a 429")
    } catch let error as HummingbirdSignInError {
      XCTAssertEqual(error, .tooManyTries(waitSeconds: 300))
      XCTAssertEqual(
        error.errorDescription,
        String(format: "nnels_error_too_many_tries".localized, HummingbirdSignInError.spokenWait(300))
      )
    }
    XCTAssertTrue(service.connections.isEmpty)
  }
}

/// Records every value one defaults key takes while it watches, through key-value observing, which
/// `UserDefaults` supports for its keys
private final class DefaultsChangeWatcher: NSObject {
  private let key: String
  private let defaults: UserDefaults
  private var isWatching = false
  private(set) var values: [String?] = []

  init(key: String, in defaults: UserDefaults) {
    self.key = key
    self.defaults = defaults
  }

  func start() {
    defaults.addObserver(self, forKeyPath: key, options: [.new], context: nil)
    isWatching = true
  }

  func stop() {
    guard isWatching else { return }
    defaults.removeObserver(self, forKeyPath: key)
    isWatching = false
  }

  override func observeValue(
    forKeyPath keyPath: String?,
    of object: Any?,
    change: [NSKeyValueChangeKey: Any]?,
    context: UnsafeMutableRawPointer?
  ) {
    values.append(change?[.newKey] as? String)
  }
}
