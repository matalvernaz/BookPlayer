//
//  HummingbirdConnectionServiceTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import XCTest

@MainActor
final class HummingbirdConnectionServiceTests: XCTestCase {
  private var suiteName: String!
  private var defaults: UserDefaults!
  private var keychain: KeychainServiceMock!
  private var http: HummingbirdHTTPStub!
  private var clock: TestClock!
  private var service: HummingbirdConnectionService!

  private let home = HummingbirdFixtures.account(id: "home", userName: "reader", password: " pass word ")
  private let other = HummingbirdFixtures.account(id: "other", userName: "second", password: "other-pass")

  override func setUp() {
    super.setUp()
    suiteName = "HummingbirdConnectionServiceTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
    keychain = KeychainServiceMock()
    http = HummingbirdHTTPStub()
    clock = TestClock()
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    service = nil
    http = nil
    keychain = nil
    clock = nil
    defaults = nil
    super.tearDown()
  }

  /// A service over `saved` connections stored as the July builds stored them, `active` chosen
  private func makeService(
    saved: [HummingbirdConnectionData] = [],
    active: String? = nil
  ) throws -> HummingbirdConnectionService {
    try HummingbirdFixtures.save(saved, active: active, keychain: keychain, defaults: defaults)
    let clock = self.clock!
    let service = HummingbirdConnectionService(
      keychainService: keychain,
      httpClient: http,
      defaults: defaults,
      waitBeforeRetry: { clock.wait($0) },
      now: { clock.now }
    )
    service.setup()
    return service
  }

  private func item(bookId: Int = 77, format: Int = 11) -> HummingbirdLibraryItem {
    HummingbirdLibraryItem(
      bookId: bookId,
      format: format,
      title: "Dune",
      downloadURL: URL(string: "https://hb.example.com/protocols/hummingbird/v1/download/\(format)/\(bookId)/")!
    )
  }

  private let signedIn = HummingbirdHTTPStub.Reply(status: 200, body: #"{"authenticated": true, "username": "reader"}"#)

  // MARK: - Keychain records from the July builds

  /// The July record shape loads through the shared store, including one saved before custom
  /// headers existed, and launch moves each to the built-in server: same id, name and password, no
  /// headers
  func testJulyRecordsLoad() throws {
    let july = """
      [{"id":"j1","url":"https://hb.example.com","serverName":"hb.example.com","userName":"reader","password":"secret","customHeaders":{"X-Proxy":"1"}},
       {"id":"j2","url":"https://old.example.com","serverName":"old","userName":"early","password":"pw"}]
      """
    keychain.entries[.hummingbirdConnection] = Data(july.utf8)

    service = try makeService()

    XCTAssertEqual(service.connections.map(\.id), ["j1", "j2"])
    let first = try XCTUnwrap(service.connections.first)
    XCTAssertEqual(first.userName, "reader")
    XCTAssertEqual(first.password, "secret")
    XCTAssertEqual(service.connections.map(\.url), [HummingbirdServer.url, HummingbirdServer.url])
    XCTAssertEqual(service.connections.map(\.serverName), [HummingbirdServer.libraryName, HummingbirdServer.libraryName])
    XCTAssertEqual(service.connections.map(\.customHeaders), [[:], [:]])
  }

  /// What the store writes back has exactly the July keys: `selectedLibraryId` and the store's
  /// `userID` and `token` are computed, so July builds read it as before
  func testASavedRecordKeepsTheJulyShape() throws {
    let july = HummingbirdConnectionData(
      id: "home",
      url: URL(string: "https://hb.example.com")!,
      serverName: "hb.example.com",
      userName: "reader",
      password: "pw",
      customHeaders: ["X-Proxy": "1"]
    )

    service = try makeService(saved: [july], active: "home")

    let data = try XCTUnwrap(keychain.entries[.hummingbirdConnection])
    let records = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    XCTAssertEqual(records.count, 1)
    XCTAssertEqual(Set(records[0].keys), ["id", "url", "serverName", "userName", "password", "customHeaders"])
    XCTAssertEqual(records[0]["url"] as? String, HummingbirdServer.url.absoluteString)
    XCTAssertEqual(records[0]["customHeaders"] as? [String: String], [:])
  }

  func testTheJulyActiveConnectionIsStillChosen() throws {
    service = try makeService(saved: [home, other], active: "other")

    XCTAssertEqual(service.connection?.id, "other")
  }

  /// The store drops a record with an empty token at launch and rewrites the Keychain without it.
  /// The name and password together are a Hummingbird account's credential, so a server that took
  /// an empty password keeps its connection
  func testAnEmptyPasswordConnectionSurvivesALaunch() throws {
    let open = HummingbirdConnectionData(
      id: "open",
      url: URL(string: "https://open.example.com")!,
      serverName: "open.example.com",
      userName: "guest",
      password: ""
    )

    service = try makeService(saved: [open])

    XCTAssertEqual(service.connections.map(\.id), ["open"])
  }

  func testWhatTheStoreReadsFromAConnection() {
    XCTAssertEqual(home.userID, "reader")
    XCTAssertEqual(home.token, "reader: pass word ")
    XCTAssertNil(home.selectedLibraryId)
  }

  // MARK: - Sign in

  /// hummingbird 0.3.1 dropped the query form: it put passwords in every access log on the way
  func testSignInSendsTheCredentialsInTheBody() async throws {
    service = try makeService()
    http.replies = [signedIn]

    try await service.signIn(username: " reader\n", password: " p@ss word ")

    let request = try XCTUnwrap(http.requests.first)
    XCTAssertEqual(request.httpMethod, "POST")
    XCTAssertEqual(request.url?.absoluteString, HummingbirdFixtures.onTheServer("protocols/hummingbird/v1/login"))
    XCTAssertNil(request.url?.query)
    XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
    let body = try XCTUnwrap(request.httpBody)
    let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
    XCTAssertEqual(fields, ["username": "reader", "password": " p@ss word "], "the name trimmed, the password as typed")
    XCTAssertEqual(service.connection?.userName, "reader")
    XCTAssertEqual(service.connection?.password, " p@ss word ")
    XCTAssertEqual(service.connection?.url, HummingbirdServer.url)
    XCTAssertEqual(service.connection?.serverName, HummingbirdServer.libraryName)
  }

  /// A wrong password at sign-in is a sign-in failure, not an expired session
  func testAWrongPasswordAtSignInSavesNothing() async throws {
    service = try makeService()
    http.replies = [.init(status: 401, body: "")]

    do {
      try await service.signIn(username: "reader", password: "bad")
      XCTFail("signed in on a 401")
    } catch let error as HummingbirdSignInError {
      XCTAssertEqual(error, .wrongNameOrPassword)
    }
    XCTAssertTrue(service.connections.isEmpty)
  }

  func testAnAnswerThatIsntASignInSavesNothing() async throws {
    service = try makeService()
    http.replies = [.init(status: 200, body: #"{"authenticated": false}"#)]

    do {
      try await service.signIn(username: "reader", password: "pw")
      XCTFail("signed in without authenticated: true")
    } catch let error as IntegrationError {
      XCTAssertEqual(error, .unexpectedResponse(code: nil))
    }
    XCTAssertTrue(service.connections.isEmpty)
  }

  /// Signing in again from an expired session updates that connection: its id is what the downloaded
  /// books' provenance names
  func testSigningInAgainKeepsTheConnectionsId() async throws {
    service = try makeService(saved: [home], active: "home")
    http.replies = [signedIn]

    try await service.signIn(username: "reader", password: "new", replacingID: "home")

    XCTAssertEqual(service.connections.map(\.id), ["home"])
    XCTAssertEqual(service.connection?.password, "new")
  }

  // MARK: - Bookshelf and search

  func testTheBookshelfKeepsAudioEditionsOnly() async throws {
    service = try makeService(saved: [home], active: "home")
    http.replies = [.init(status: 200, body: """
      {"items": [
        {"id": 77, "title": "Dune (DAISY 2.02 Audio)", "url": "https://hb.example.com/protocols/hummingbird/v1/download/11/77/", "due_date": "2026-11-01T00:00:00+00:00"},
        {"id": 77, "title": "Dune (Braille)", "url": "https://hb.example.com/protocols/hummingbird/v1/download/7/77/"},
        {"id": 88, "title": "Emma (MP3)", "url": "https://hb.example.com/protocols/hummingbird/v1/download/4/88/"}
      ]}
      """)]

    let items = try await service.fetchBookshelf()

    XCTAssertEqual(items.map(\.id), ["77-11", "88-4"])
    XCTAssertEqual(items.first?.dueDate, Date(timeIntervalSince1970: 1_793_491_200))
    XCTAssertNil(items.last?.dueDate)
    let request = try XCTUnwrap(http.requests.first)
    let url = try XCTUnwrap(request.url)
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), HummingbirdFixtures.basic("reader", " pass word "))
    XCTAssertEqual(
      URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
      [URLQueryItem(name: "username", value: "reader")]
    )
  }

  func testSearchGoesToTheActiveConnection() async throws {
    service = try makeService(saved: [home, other], active: "other")
    http.replies = [.init(status: 200, body: #"{"items": []}"#)]

    _ = try await service.search(query: "  dune  ")

    let request = try XCTUnwrap(http.requests.first)
    let url = try XCTUnwrap(request.url)
    XCTAssertEqual(url.host, HummingbirdServer.url.host)
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), HummingbirdFixtures.basic("second", "other-pass"))
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    XCTAssertTrue(query.contains(URLQueryItem(name: "q", value: "dune")))
  }

  /// Headers saved for an old server's proxy go nowhere, even one named Authorization: the request goes
  /// to the built-in server with the reader's NNELS credentials only
  func testAnOldServersProxyHeadersAreNeverSent() async throws {
    let proxied = HummingbirdConnectionData(
      id: "proxied",
      url: URL(string: "https://proxied.example.com")!,
      serverName: "proxied",
      userName: "reader",
      password: "pw",
      customHeaders: ["Authorization": "Bearer proxy-token", "X-Proxy": "1"]
    )
    service = try makeService(saved: [proxied], active: "proxied")
    http.replies = [.init(status: 200, body: #"{"items": []}"#)]

    _ = try await service.fetchBookshelf()

    let request = try XCTUnwrap(http.requests.first)
    XCTAssertEqual(request.url?.host, HummingbirdServer.url.host)
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), HummingbirdFixtures.basic("reader", "pw"))
    XCTAssertNil(request.value(forHTTPHeaderField: "X-Proxy"))
  }

  /// A 401 or 403 from a saved connection is an expired session, so the UI offers to sign in again
  /// and keeps the connection
  func testAnAuthenticated401Or403IsAnExpiredSession() async throws {
    service = try makeService(saved: [home], active: "home")

    for status in [401, 403] {
      http.replies = [.init(status: status, body: "")]
      do {
        _ = try await service.fetchBookshelf()
        XCTFail("\(status) passed")
      } catch let error as IntegrationError {
        XCTAssertEqual(error, .sessionExpired(serverName: HummingbirdServer.libraryName))
      }
    }
    XCTAssertEqual(service.connections.map(\.id), ["home"])
  }

  // MARK: - Returns

  func testAReturnGoesToTheNamedConnection() async throws {
    service = try makeService(saved: [home, other], active: "home")

    try await service.returnBook(bookId: "88", connectionId: "other")

    let request = try XCTUnwrap(http.requests.first)
    XCTAssertEqual(request.httpMethod, "POST")
    XCTAssertEqual(request.url?.absoluteString, HummingbirdFixtures.onTheServer("protocols/hummingbird/v1/bookshelf/remove/88"))
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), HummingbirdFixtures.basic("second", "other-pass"))
  }

  /// Servers can reuse numeric ids, so a book whose connection is gone is never returned to another
  func testAReturnToARemovedConnectionSendsNothing() async throws {
    service = try makeService(saved: [home], active: "home")

    do {
      try await service.returnBook(bookId: "88", connectionId: "gone")
      XCTFail("returned to a removed connection")
    } catch let error as URLError {
      XCTAssertEqual(error.code, .userAuthenticationRequired)
    }
    XCTAssertTrue(http.requests.isEmpty)
  }

  // MARK: - Resources

  private let resourcesBody = """
    {"contentId": "77", "format": 11, "resources": [
      {"uri": "https://hb.example.com/protocols/hummingbird/v1/download/11/77/file/01.mp3", "mimeType": "audio/mpeg", "size": 10, "localURI": "01.mp3"},
      {"uri": "https://hb.example.com/protocols/hummingbird/v1/download/11/77/file/ncc.html", "mimeType": "text/html", "size": 2, "localURI": "ncc.html"}
    ]}
    """

  /// A book the server is still fetching answers 503 with Retry-After until it's ready
  func testTheResourcePollWaitsForThePreparedBook() async throws {
    service = try makeService(saved: [home], active: "home")
    http.replies = [
      .init(status: 503, body: "", headers: ["Retry-After": "5"]),
      .init(status: 503, body: "", headers: ["Retry-After": "7"]),
      .init(status: 200, body: resourcesBody),
    ]

    let resources = try await service.fetchResources(item(), connectionId: "home")

    XCTAssertEqual(resources.map(\.localURI), ["01.mp3", "ncc.html"])
    XCTAssertEqual(clock.waits, [5_000_000_000, 7_000_000_000])
    XCTAssertEqual(http.requests.count, 3)
    XCTAssertEqual(
      http.requests.first?.url?.absoluteString,
      HummingbirdFixtures.onTheServer("protocols/hummingbird/v1/resources/11/77")
    )
    XCTAssertTrue(http.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == HummingbirdFixtures.basic("reader", " pass word ") })
  }

  /// A broken or hostile Retry-After can't make the poll spin or stall: 1...30 seconds, 10 when it
  /// isn't a number
  func testRetryAfterIsClampedAtBothEnds() {
    func wait(_ header: String?) -> Int {
      let response = HTTPURLResponse(
        url: URL(string: "https://hb.example.com")!,
        statusCode: 503,
        httpVersion: nil,
        headerFields: header.map { ["Retry-After": $0] } ?? [:]
      )!
      return HummingbirdConnectionService.retryAfterSeconds(response)
    }

    XCTAssertEqual(wait("0"), 1)
    XCTAssertEqual(wait("-5"), 1)
    XCTAssertEqual(wait("12"), 12)
    XCTAssertEqual(wait("999999"), 30)
    XCTAssertEqual(wait("Wed, 21 Oct 2026 07:28:00 GMT"), 10)
    XCTAssertEqual(wait(nil), 10)
  }

  /// The poll gives up once its 20 minutes have passed, on the clock its own waits move
  func testTheResourcePollGivesUpAfterItsBudget() async throws {
    service = try makeService(saved: [home], active: "home")
    http.replies = [.init(status: 503, body: "", headers: ["Retry-After": "30"])]

    do {
      _ = try await service.fetchResources(item(), connectionId: "home")
      XCTFail("polled forever")
    } catch let error as IntegrationError {
      XCTAssertEqual(error, .unexpectedResponse(code: 503))
    }
    let waited = clock.waits.reduce(0, +) / 1_000_000_000
    XCTAssertGreaterThanOrEqual(waited, UInt64(HummingbirdConnectionService.resourcePollBudget))
    XCTAssertLessThanOrEqual(waited, UInt64(HummingbirdConnectionService.resourcePollBudget) + 30)
  }

  /// A cancel that arrives while the poll waits (the banner closed) stops it before it asks again
  func testACancelDuringTheWaitStopsThePoll() async throws {
    try keychain.set([home], key: .hummingbirdConnection)
    defaults.set("home", forKey: HummingbirdFixtures.activeConnectionDefaultsKey)
    let clock = self.clock!
    let cancelling = HummingbirdConnectionService(
      keychainService: keychain,
      httpClient: http,
      defaults: defaults,
      waitBeforeRetry: { _ in withUnsafeCurrentTask { $0?.cancel() } },
      now: { clock.now }
    )
    cancelling.setup()
    http.replies = [.init(status: 503, body: "", headers: ["Retry-After": "1"])]
    let item = item()

    let poll = Task { try await cancelling.fetchResources(item, connectionId: "home") }

    do {
      _ = try await poll.value
      XCTFail("a cancelled poll finished")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    XCTAssertEqual(http.requests.count, 1)
  }

  /// The resource list and the file requests use the connection the book was listed on, whichever is
  /// active by the time the server has the book ready
  func testResourceRequestsCarryTheirOwnConnectionsCredentials() throws {
    service = try makeService(saved: [home, other], active: "home")
    let resource = file(at: HummingbirdFixtures.onTheServer("protocols/hummingbird/v1/download/4/88/file/01.mp3"))

    let request = try service.createResourceDownloadRequest(resource, connectionId: "other")

    XCTAssertEqual(request.url, URL(string: resource.uri))
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), HummingbirdFixtures.basic("second", "other-pass"))
    XCTAssertThrowsError(try service.createResourceDownloadRequest(resource, connectionId: "gone"))
  }

  /// Whatever the resource list says, the reader's password goes only to the built-in server over https
  func testAFileAnywhereElseGetsNoPassword() throws {
    service = try makeService(saved: [home], active: "home")
    let path = "/protocols/hummingbird/v1/download/4/88/file/01.mp3"
    let host = try XCTUnwrap(HummingbirdServer.url.host)
    let elsewhere = [
      "http://\(host)\(path)",
      "https://other.example.com\(path)",
      "https://\(host):8443\(path)",
      "https://someone:secret@\(host)\(path)",
      "https://\(host).evil.example\(path)",
    ]

    for address in elsewhere {
      XCTAssertThrowsError(try service.createResourceDownloadRequest(file(at: address), connectionId: "home"), address)
    }
    XCTAssertTrue(http.requests.isEmpty)
  }

  private func file(at address: String) -> DODPResource {
    DODPResource(uri: address, mimeType: "audio/mpeg", size: 1, localURI: "01.mp3")
  }

  func testResourcesFromARemovedConnectionSendNothing() async throws {
    service = try makeService(saved: [home], active: "home")

    do {
      _ = try await service.fetchResources(item(), connectionId: "gone")
      XCTFail("fetched from a removed connection")
    } catch let error as URLError {
      XCTAssertEqual(error.code, .userAuthenticationRequired)
    }
    XCTAssertTrue(http.requests.isEmpty)
  }
}
