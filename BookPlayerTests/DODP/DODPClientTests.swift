//
//  DODPClientTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// The DAISY Online client against a fake service (fork): the sign-in sequence, the session cookie, the
/// retry rules, whole content lists, and the failures a caller is told about.
final class DODPClientTests: XCTestCase {
  private var transport: DODPFakeTransport!
  private var clock: TestClock!

  override func setUp() {
    super.setUp()
    transport = DODPFakeTransport()
    clock = TestClock()
  }

  private func makeClient(username: String = "reader", url: URL = DODPFixtures.serviceURL) throws -> DODPClient {
    try DODPFixtures.client(transport: transport, username: username, url: url, sleep: { [clock] in clock!.wait($0) })
  }

  private let signIn: [DODPOperation] = [.logOn, .getServiceAttributes, .setReadingSystemAttributes]

  private func assertFails(
    _ expected: DODPError,
    _ call: () async throws -> Any,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async {
    do {
      _ = try await call()
      XCTFail("expected \(expected)", file: file, line: line)
    } catch {
      XCTAssertEqual(error as? DODPError, expected, file: file, line: line)
    }
  }

  // MARK: - Session

  func testTheFirstCallSignsInInOrderAndCarriesTheSessionCookie() async throws {
    transport.script(.getContentList, .reply(DODPFixtures.contentList(ids: ["a"])))

    let list = try await makeClient().contentList(DODPContentListID.issued)

    XCTAssertEqual(list.items.map(\.id), ["a"])
    XCTAssertEqual(transport.operations, signIn + [.getContentList])
    let logOn = try XCTUnwrap(transport.sent(.logOn).first)
    XCTAssertNil(logOn.value(forHTTPHeaderField: "Cookie"))
    XCTAssertEqual(logOn.httpMethod, "POST")
    XCTAssertEqual(logOn.url, DODPFixtures.serviceURL)
    XCTAssertEqual(logOn.value(forHTTPHeaderField: "Content-Type"), "text/xml; charset=utf-8")
    XCTAssertEqual(logOn.value(forHTTPHeaderField: "SOAPAction"), "\"/logOn\"")
    XCTAssertEqual(try DODPFakeTransport.body(of: logOn).childText("password"), "secret")
    for request in transport.sent.dropFirst() {
      XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "PHPSESSID=s1")
    }
  }

  func testSigningInGivesWhatTheServiceCanDo() async throws {
    let client = try makeClient()

    let attributes = try await client.signIn()
    _ = try await client.signIn()

    XCTAssertEqual(attributes.serviceProviderID, "org-cnib")
    XCTAssertEqual(transport.operations, signIn, "a second sign-in uses the session there is")
  }

  func testAWrongPasswordIsSaidAndNothingElseIsAsked() async throws {
    transport.script(.logOn, .reply(DODPFixtures.result(.logOn, "false")))
    let client = try makeClient()

    await assertFails(.signInRefused) { try await client.contentList("issued") }
    XCTAssertEqual(transport.operations, [.logOn])
  }

  func testAServiceThatWontServeThisAppIsSaid() async throws {
    transport.script(.setReadingSystemAttributes, .reply(DODPFixtures.result(.setReadingSystemAttributes, "false")))
    let client = try makeClient()

    await assertFails(.readingSystemRefused) { try await client.signIn() }
  }

  func testAnAddressThatIsntHTTPSIsRefused() {
    XCTAssertThrowsError(try makeClient(url: URL(string: "http://dodp.example.org/")!)) { error in
      XCTAssertEqual(error as? DODPError, .insecureAddress)
    }
    XCTAssertThrowsError(try makeClient(url: URL(string: "dodp.example.org")!))
  }

  // MARK: - Retry rules

  func testALostSessionIsStartedAgainOnceAndTheCallAskedAgain() async throws {
    transport.script(.getContentList, .fault(.noActiveSession), .reply(DODPFixtures.contentList(ids: ["a"])))

    let list = try await makeClient().contentList("issued")

    XCTAssertEqual(list.items.map(\.id), ["a"])
    XCTAssertEqual(transport.operations, signIn + [.getContentList] + signIn + [.getContentList])
    XCTAssertEqual(transport.sent(.getContentList).last?.value(forHTTPHeaderField: "Cookie"), "PHPSESSID=s2")
  }

  func testASessionThatNeverFinishedStartingIsStartedAgain() async throws {
    transport.script(.getContentMetadata, .fault(.invalidOperation), .reply(DODPFixtures.contentMetadata))

    let metadata = try await makeClient().metadata("cela-1234")

    XCTAssertEqual(metadata.title, "The Hidden Life of Trees")
    XCTAssertEqual(transport.sent(.logOn).count, 2)
  }

  func testASessionLostAgainAfterStartingAgainFails() async throws {
    transport.script(.getContentList, .fault(.noActiveSession))
    let client = try makeClient()

    await assertFails(.fault(.getContentList, DODPFault(kind: .noActiveSession))) { try await client.contentList("issued") }
    XCTAssertEqual(transport.sent(.logOn).count, 2)
  }

  func testAServiceErrorIsAskedAgainOnceAfterAPause() async throws {
    transport.script(.getContentResources, .fault(.internalServerError), .reply(DODPFixtures.resources([("1.mp3", "audio/mpeg", 3)])))

    let resources = try await makeClient().resources("c1")

    XCTAssertEqual(resources.resources.count, 1)
    XCTAssertEqual(transport.sent(.getContentResources).count, 2)
    XCTAssertEqual(transport.sent(.logOn).count, 1)
    XCTAssertEqual(clock.waits, [2_000_000_000])
  }

  func testAServiceErrorTwiceFails() async throws {
    transport.script(.getContentResources, .fault(.internalServerError))
    let client = try makeClient()

    await assertFails(.fault(.getContentResources, DODPFault(kind: .internalServerError))) { try await client.resources("c1") }
    XCTAssertEqual(transport.sent(.getContentResources).count, 2)
  }

  /// An account removed while a download waits to ask again: the client must not sign in again with
  /// the old password when the pause ends
  func testARetiredClientNeverSignsInAgainWhenARetryWakes() async throws {
    transport.script(.getContentResources, .fault(.internalServerError), .reply(DODPFixtures.resources([("1.mp3", "audio/mpeg", 3)])))
    let pause = TestGate()
    let client = try DODPFixtures.client(transport: transport, sleep: { _ in await pause.wait() })
    let call = Task { try await client.resources("c1") }
    let paused = await pause.waiter()
    XCTAssertTrue(paused, "the retry never paused")

    await client.retire()
    pause.open()

    do {
      _ = try await call.value
      XCTFail("expected the retired client's call to stop")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    XCTAssertEqual(transport.sent(.logOn).count, 1, "signed in once, before it was retired")
    XCTAssertEqual(transport.sent(.getContentResources).count, 1)
  }

  /// Asks for a book's files and retires the client while `answer` is on its way, then lets it land.
  /// Whoever asked must hear the account is gone (a CancellationError), whatever the answer was.
  private func retireWhileTheAnswerComes(
    _ answer: DODPFakeTransport.Answer,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async throws -> DODPClient {
    transport.script(.getContentResources, answer)
    let gate = TestGate()
    transport.hold(.getContentResources, at: gate)
    let client = try makeClient()
    let call = Task { try await client.resources("c1") }
    let asked = await gate.waiter()
    XCTAssertTrue(asked, "the call never went out", file: file, line: line)

    await client.retire()
    gate.open()

    do {
      _ = try await call.value
      XCTFail("expected the retired client to stop", file: file, line: line)
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)", file: file, line: line)
    }
    return client
  }

  /// The account goes while a call's answer is on its way: whoever asked hears the account is gone, not
  /// the answer
  func testAnAnswerThatLandsAfterRetirementIsDropped() async throws {
    let client = try await retireWhileTheAnswerComes(
      .reply(DODPFixtures.resources([("1.mp3", "audio/mpeg", 3)]), headers: ["Set-Cookie": "PHPSESSID=late; path=/"])
    )

    let noCookie = await client.cookies.isEmpty
    XCTAssertTrue(noCookie, "the late answer brought its session's cookie back")
  }

  /// While a retired client's logOff is on its way, its session is still kept: nothing may use it
  func testACallWhileRetiringIsRefused() async throws {
    let client = try makeClient()
    try await client.signIn()
    let logOff = TestGate()
    transport.hold(.logOff, at: logOff)
    let retiring = Task { await client.retire() }
    let loggingOff = await logOff.waiter()
    XCTAssertTrue(loggingOff, "logOff never went out")

    do {
      _ = try await client.resources("c1")
      XCTFail("expected the retiring client to refuse")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    logOff.open()
    await retiring.value
    XCTAssertTrue(transport.sent(.getContentResources).isEmpty)
  }

  /// A call in flight hears the session is gone after the client was retired: no session starts again
  func testASessionLostAfterRetirementIsNotStartedAgain() async throws {
    _ = try await retireWhileTheAnswerComes(.fault(.noActiveSession))

    XCTAssertEqual(transport.sent(.logOn).count, 1, "signed in once, before it was retired")
  }

  func testARetiredClientRefusesEveryCallWithoutSigningIn() async throws {
    let client = try makeClient()
    try await client.signIn()

    await client.retire()

    do {
      try await client.issue("c1")
      XCTFail("expected a retired client to refuse")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    do {
      try await client.signIn()
      XCTFail("expected a retired client to refuse to sign in")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    XCTAssertEqual(transport.operations, signIn + [.logOff])
  }

  func testOtherFaultsGoStraightToTheCaller() async throws {
    for kind in [DODPFaultKind.invalidParameter, .operationNotSupported] {
      transport = DODPFakeTransport()
      transport.script(.getQuestions, .fault(kind))
      let client = try makeClient()

      await assertFails(.fault(.getQuestions, DODPFault(kind: kind))) { try await client.questions(answering: [.mainMenu]) }
      XCTAssertEqual(transport.sent(.getQuestions).count, 1, "\(kind)")
    }
    XCTAssertEqual(clock.waits, [])
  }

  func testCallsMadeTogetherShareOneSignIn() async throws {
    transport.script(.getContentMetadata, .reply(DODPFixtures.contentMetadata))
    let client = try makeClient()

    async let first = client.metadata("a")
    async let second = client.metadata("b")
    _ = try await (first, second)

    XCTAssertEqual(transport.sent(.logOn).count, 1)
  }

  func testCallsThatLoseTheSessionTogetherStartOnlyOneMore() async throws {
    let client = try makeClient()
    try await client.signIn()
    transport.script(.getContentMetadata, .fault(.noActiveSession), .fault(.noActiveSession), .reply(DODPFixtures.contentMetadata))
    transport.holdUntil(2, callsOf: .getContentMetadata)

    async let first = client.metadata("a")
    async let second = client.metadata("b")
    _ = try await (first, second)

    XCTAssertEqual(transport.sent(.logOn).count, 2)
    XCTAssertEqual(transport.sent(.getContentMetadata).count, 4)
  }

  // MARK: - Content lists

  func testAListGivenOnlyAsATotalIsAskedForByNumber() async throws {
    transport.script(
      .getContentList,
      .reply(DODPFixtures.contentList(ids: [], total: 3)),
      .reply(DODPFixtures.contentList(ids: ["a", "b", "c"], total: 3, first: 0))
    )

    let list = try await makeClient().contentList("issued")

    XCTAssertEqual(list.items.map(\.id), ["a", "b", "c"])
    let asked = try transport.sent(.getContentList).map { try DODPFakeTransport.body(of: $0).children.map(\.trimmedText) }
    XCTAssertEqual(asked, [["issued", "0", "-1"], ["issued", "0", "2"]])
  }

  func testAListHandedOverInPartsIsGatheredWhole() async throws {
    transport.script(
      .getContentList,
      .reply(DODPFixtures.contentList(ids: ["a", "b"], total: 5, first: 0)),
      .reply(DODPFixtures.contentList(ids: ["c", "d"], total: 5, first: 2)),
      .reply(DODPFixtures.contentList(ids: ["e"], total: 5, first: 4))
    )

    let list = try await makeClient().contentList("issued")

    XCTAssertEqual(list.items.map(\.id), ["a", "b", "c", "d", "e"])
    XCTAssertEqual(list.totalItems, 5)
    let ranges = try transport.sent(.getContentList).map { try DODPFakeTransport.body(of: $0).children.dropFirst().map(\.trimmedText) }
    XCTAssertEqual(ranges, [["0", "-1"], ["2", "4"], ["4", "4"]])
  }

  func testCELAsEmptyBookshelfIsAskedForOnce() async throws {
    transport.script(.getContentList, .reply(DODPFixtures.celaEmptyBookshelf))

    let list = try await makeClient().contentList("issued")

    XCTAssertEqual(list.items.map(\.id), [])
    XCTAssertEqual(list.totalItems, 0)
    XCTAssertEqual(transport.sent(.getContentList).count, 1)
  }

  func testPagingStopsWhenNothingNewComes() async throws {
    transport.script(.getContentList, .reply(DODPFixtures.contentList(ids: ["a"], total: 3)), .reply(DODPFixtures.contentList(ids: ["a"], total: 3)))

    let list = try await makeClient().contentList("issued")

    XCTAssertEqual(list.items.map(\.id), ["a"])
    XCTAssertEqual(transport.sent(.getContentList).count, 2)
  }

  // MARK: - Failures and the rest

  func testARedirectedCallIsntFollowed() async throws {
    transport.script(.logOn, .reply(Data(), status: 302, headers: ["Location": "https://elsewhere.example/"]))
    let client = try makeClient()

    await assertFails(.redirected(.logOn)) { try await client.signIn() }
    XCTAssertEqual(transport.operations, [.logOn])
  }

  func testAConnectionFailureIsSaidAndACancelIsACancel() async throws {
    transport.script(.logOn, .fail(URLError(.notConnectedToInternet)))
    let client = try makeClient()
    await assertFails(.transport(.logOn, .notConnectedToInternet)) { try await client.signIn() }

    transport.script(.logOn, .fail(URLError(.cancelled)))
    do {
      try await client.signIn()
      XCTFail("expected a cancel")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
  }

  func testBorrowingAndReturningSayWhenRefused() async throws {
    let client = try makeClient()
    try await client.issue("c1")
    try await client.giveBack("c1")

    transport.script(.returnContent, .reply(DODPFixtures.result(.returnContent, "false")))
    await assertFails(.refused(.returnContent)) { try await client.giveBack("c1") }
    XCTAssertEqual(try transport.sent(.issueContent).map { try DODPFakeTransport.body(of: $0).childText("contentID") }, ["c1"])
  }

  func testSigningOutEndsTheSessionAndTheNextCallStartsAnother() async throws {
    let client = try makeClient()
    try await client.signIn()

    await client.signOut()
    try await client.issue("c1")

    XCTAssertEqual(transport.operations, signIn + [.logOff] + signIn + [.issueContent])
    XCTAssertEqual(transport.sent(.logOff).first?.value(forHTTPHeaderField: "Cookie"), "PHPSESSID=s1")
    XCTAssertEqual(transport.sent(.issueContent).first?.value(forHTTPHeaderField: "Cookie"), "PHPSESSID=s2")
  }

  /// CELA answers logOff with false even for a session it has just ended
  func testCELAsFalseSignOutStillEndsTheSession() async throws {
    transport.script(.logOff, .reply(DODPFixtures.celaLogOff))
    let client = try makeClient()
    try await client.signIn()

    await client.signOut()
    try await client.issue("c1")

    XCTAssertEqual(transport.operations, signIn + [.logOff] + signIn + [.issueContent])
    XCTAssertEqual(transport.sent(.issueContent).first?.value(forHTTPHeaderField: "Cookie"), "PHPSESSID=s2")
  }

  func testTwoAccountsOnOneServiceNeverShareASession() async throws {
    let first = try makeClient(username: "first")
    let second = try makeClient(username: "second")

    try await first.signIn()
    try await second.signIn()
    try await first.issue("a")
    try await second.issue("b")

    let logOns = transport.sent(.logOn)
    XCTAssertEqual(logOns.map { $0.value(forHTTPHeaderField: "Cookie") }, [nil, nil])
    XCTAssertEqual(transport.sent(.issueContent).map { $0.value(forHTTPHeaderField: "Cookie") }, ["PHPSESSID=s1", "PHPSESSID=s2"])
  }
}
