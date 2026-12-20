//
//  DODPClient.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Talks to one DAISY Online (DODP 1.0) service as one account (fork): CELA's Direct to Player, or any
/// other library that speaks the protocol.
///
/// A session starts with logOn, getServiceAttributes and setReadingSystemAttributes, in that order;
/// the first call that needs one starts it. When the service says the session is gone (noActiveSession,
/// or invalidOperation, which KADOS-based services answer when a session never finished starting), the
/// session is started again once, quietly, and the call asked again. A service error (internalServerError)
/// is asked again once, after a pause. Anything else goes to the caller.
actor DODPClient: BPLogger {
  struct Account: Sendable {
    let serviceURL: URL
    let username: String
    let password: String
  }

  /// The pause before asking again after a service error
  static let serverErrorRetryDelay: Duration = .seconds(2)
  /// How many more requests a content list may take when a service hands it over in parts
  static let maximumContentListRequests = 50

  private let account: Account
  private let readingSystem: DODPReadingSystemAttributes
  private let transport: DODPTransport
  private let sleep: DODPPause
  let cookies: DODPCookieJar

  /// What the service said it can do, once a session has started
  private(set) var serviceAttributes: DODPServiceAttributes?
  /// The session starting now, which every call waiting for one shares
  private var sessionStart: Task<DODPServiceAttributes, Error>?
  /// Counts sessions started, so calls that failed together on one lost session start only one more
  private var sessionNumber = 0
  /// Set for good once the account is removed or signed in again: no session starts after it, so a
  /// call still in flight (a download waiting to ask again) can't sign in with the old password
  private(set) var isRetired = false
  /// Tells this client from the one that replaced it when its account signed in again, so a screen built
  /// on it is built again on the new one
  nonisolated let instanceID = UUID()

  /// Refuses an address that isn't https: the password goes in the body of the first call
  init(
    account: Account,
    readingSystem: DODPReadingSystemAttributes,
    transport: DODPTransport = DODPSessionTransport(),
    sleep: @escaping DODPPause = DODPPauses.real
  ) throws {
    guard account.serviceURL.scheme?.lowercased() == "https", let origin = DODPOrigin(url: account.serviceURL) else {
      throw DODPError.insecureAddress
    }
    self.account = account
    self.readingSystem = readingSystem
    self.transport = transport
    self.sleep = sleep
    self.cookies = DODPCookieJar(origin: origin)
  }

  // MARK: - Operations

  /// Starts a session if there isn't one, and gives what the service can do
  @discardableResult
  func signIn() async throws -> DODPServiceAttributes {
    // Before the session kept: it stays until a retired client's logOff has had its answer
    try refuseIfRetired()
    if let serviceAttributes {
      return serviceAttributes
    }
    return try await startSession(replacing: sessionNumber)
  }

  /// The whole of a content list, however many requests the service needs to hand it over. A service
  /// that answers a request with no upper bound with only a total, or with part of the list, is asked
  /// for the rest by number. Paging stops when a request brings nothing new
  func contentList(_ id: String) async throws -> DODPContentList {
    let first = try await perform(.wholeContentList(id), read: DODPContentList.init(response:))
    var items = first.items
    var seen = Set(items.map(\.id))
    var requests = 1
    while items.count < first.totalItems, requests < Self.maximumContentListRequests {
      let next = try await perform(
        .getContentList(id: id, firstItem: items.count, lastItem: first.totalItems - 1),
        read: DODPContentList.init(response:)
      )
      requests += 1
      let new = next.items.filter { seen.insert($0.id).inserted }
      guard !new.isEmpty else {
        // Not the list's id: a search's list can name what the reader looked for
        Self.logger.warning("DODP: a content list stopped at \(items.count) of \(first.totalItems) items")
        break
      }
      items += new
    }
    return DODPContentList(
      id: first.id.isEmpty ? id : first.id,
      label: first.label,
      totalItems: first.totalItems,
      items: items
    )
  }

  func metadata(_ contentID: String) async throws -> DODPContentMetadata {
    try await perform(.getContentMetadata(contentID: contentID)) {
      try DODPContentMetadata(response: $0, contentID: contentID)
    }
  }

  func resources(_ contentID: String) async throws -> DODPResourceList {
    try await perform(.getContentResources(contentID: contentID), read: DODPResourceList.init(response:))
  }

  /// Borrows a book. The specification answers true for a book already on loan, so asking twice is safe
  func issue(_ contentID: String) async throws {
    try await performExpectingTrue(.issueContent(contentID: contentID))
  }

  func giveBack(_ contentID: String) async throws {
    try await performExpectingTrue(.returnContent(contentID: contentID))
  }

  func questions(answering responses: [DODPUserResponse]) async throws -> DODPQuestions {
    try await perform(.getQuestions(responses), read: DODPQuestions.init(response:))
  }

  /// Ends the session for good: the account was removed or signed in again. Every call from now on,
  /// one in flight included, stops with `CancellationError` instead of starting a session
  func retire() async {
    isRetired = true
    await signOut()
  }

  /// Ends the session. Best effort: a session the service already dropped is just as ended
  func signOut() async {
    sessionStart?.cancel()
    sessionStart = nil
    if serviceAttributes != nil {
      do {
        // Its answer isn't read: CELA says false even for a session it has just ended
        _ = try await send(.logOff)
      } catch {
        Self.logger.info("DODP: logOff failed, the session is dropped anyway: \(DODPLogDescription.of(error), privacy: .public)")
      }
    }
    serviceAttributes = nil
    cookies.removeAll()
  }

  // MARK: - Session

  /// Starts a session, unless one has started since session `number` was found lost, in which case
  /// that one is used. Every caller waiting meanwhile shares the one start
  private func startSession(replacing number: Int) async throws -> DODPServiceAttributes {
    try refuseIfRetired()
    if let sessionStart {
      return try await sessionStart.value
    }
    if number != sessionNumber, let serviceAttributes {
      return serviceAttributes
    }
    let start = Task { try await self.runSessionStart() }
    sessionStart = start
    defer { sessionStart = nil }
    let attributes = try await start.value
    guard !isRetired else {
      // Retired while it started: the session is the service's to drop, and nothing here keeps it
      cookies.removeAll()
      throw CancellationError()
    }
    sessionNumber += 1
    serviceAttributes = attributes
    return attributes
  }

  private func runSessionStart() async throws -> DODPServiceAttributes {
    serviceAttributes = nil
    cookies.removeAll()
    let logOn = try await send(.logOn(username: account.username, password: account.password))
    guard try DODPResponseReader.booleanResult(of: logOn, operation: .logOn) else {
      throw DODPError.signInRefused
    }
    let attributes = try DODPServiceAttributes(response: try await send(.getServiceAttributes))
    let accepted = try await send(.setReadingSystemAttributes(readingSystem))
    guard try DODPResponseReader.booleanResult(of: accepted, operation: .setReadingSystemAttributes) else {
      throw DODPError.readingSystemRefused
    }
    // Nothing of the library's answers: they're its own words, with nothing to say they're fit for a log
    Self.logger.info("DODP: session started")
    return attributes
  }

  // MARK: - Calls

  private func performExpectingTrue(_ request: DODPRequest) async throws {
    let answer = try await perform(request) { try DODPResponseReader.booleanResult(of: $0, operation: request.operation) }
    guard answer else {
      throw DODPError.refused(request.operation)
    }
  }

  /// Sends `request` in a session, applying the retry rules, and reads the answer
  private func perform<Answer>(_ request: DODPRequest, read: (DODPXMLElement) throws -> Answer) async throws -> Answer {
    var restartedSession = false
    var retriedServerError = false
    while true {
      try await signIn()
      let number = sessionNumber
      do {
        let answer = try await send(request)
        // Retired while the answer was on its way: the account is gone, and its answer with it
        try refuseIfRetired()
        return try read(answer)
      } catch let error as DODPError {
        let kind = error.faultKind
        if kind == .noActiveSession || kind == .invalidOperation, !restartedSession {
          Self.logger.info("DODP: \(request, privacy: .public) found the session gone, starting another")
          restartedSession = true
          _ = try await startSession(replacing: number)
          continue
        }
        if kind == .internalServerError, !retriedServerError {
          Self.logger.info("DODP: \(request, privacy: .public) met a service error, asking again")
          retriedServerError = true
          try await sleep(Self.serverErrorRetryDelay)
          continue
        }
        throw error
      }
    }
  }

  private func refuseIfRetired() throws {
    if isRetired {
      throw CancellationError()
    }
  }

  /// One call over the transport: the request built, the cookie added, the answer's cookies kept and
  /// its response element found
  private func send(_ request: DODPRequest) async throws -> DODPXMLElement {
    let operation = request.operation
    var urlRequest = URLRequest(url: account.serviceURL)
    urlRequest.httpMethod = "POST"
    urlRequest.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
    urlRequest.setValue(operation.soapAction, forHTTPHeaderField: "SOAPAction")
    urlRequest.httpBody = DODPEnvelope.data(for: request)
    cookies.apply(to: &urlRequest)

    let data: Data
    let response: HTTPURLResponse
    do {
      (data, response) = try await transport.send(urlRequest)
    } catch let error as URLError {
      if error.code == .cancelled {
        throw CancellationError()
      }
      throw DODPError.transport(operation, error.code)
    }
    // A retired client's session is over: an answer that lands later mustn't bring its cookie back
    if !isRetired {
      cookies.store(from: response)
    }
    if Self.redirectStatuses.contains(response.statusCode) {
      throw DODPError.redirected(operation)
    }
    do {
      return try DODPResponseReader.responseElement(of: data, status: response.statusCode, operation: operation)
    } catch let error as DODPError {
      Self.logger.warning("DODP: \(request, privacy: .public) failed: \(DODPLogDescription.of(error), privacy: .public)")
      throw error
    }
  }

  private static let redirectStatuses = 300..<400
}
