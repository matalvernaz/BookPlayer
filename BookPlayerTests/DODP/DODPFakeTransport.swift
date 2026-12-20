//
//  DODPFakeTransport.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

@testable import BookPlayer

/// A DAISY Online service for client tests (fork). Signs in anyone (each logOn sets a new session cookie,
/// s1, s2...), answers getServiceAttributes as CELA does, accepts the reading system, and answers other
/// calls from a script per operation. Records every request.
final class DODPFakeTransport: DODPTransport, @unchecked Sendable {
  enum Answer {
    case reply(Data, status: Int = 200, headers: [String: String] = [:])
    case fail(URLError)

    /// A SOAP fault of `kind`, sent as services send one: status 500, the kind named in its detail
    static func fault(_ kind: DODPFaultKind) -> Answer {
      .reply(DODPFixtures.fault(detail: kind.rawValue + "Fault"), status: 500)
    }
  }

  private let lock = NSLock()
  private var script: [DODPOperation: [Answer]] = [:]
  private var requests: [URLRequest] = []
  private var sessions = 0
  private var listAnswers: [String: Answer] = [:]
  /// Requests for this operation wait until this many have come, then all are answered
  private var gate: (operation: DODPOperation, count: Int)?
  private var waiting: [CheckedContinuation<Void, Never>] = []
  /// Requests for an operation that wait at a test's gate before they're answered
  private var holds: [DODPOperation: TestGate] = [:]

  /// Answers the next calls of `operation` in order; the last answer repeats
  func script(_ operation: DODPOperation, _ answers: Answer...) {
    lock.withLock { script[operation] = answers }
  }

  /// Answers getContentList by the list asked for, ahead of any script: for a caller that asks for
  /// several lists at once, in no fixed order
  func answerContentListsByID(_ answers: [String: Answer]) {
    lock.withLock { listAnswers = answers }
  }

  func holdUntil(_ count: Int, callsOf operation: DODPOperation) {
    lock.withLock { gate = (operation, count) }
  }

  /// Answers calls of `operation` only once `gate` opens, so a test can act while one is on its way
  func hold(_ operation: DODPOperation, at gate: TestGate) {
    lock.withLock { holds[operation] = gate }
  }

  var sent: [URLRequest] { lock.withLock { requests } }

  var operations: [DODPOperation] {
    sent.compactMap(Self.operation)
  }

  func sent(_ operation: DODPOperation) -> [URLRequest] {
    sent.filter { Self.operation(of: $0) == operation }
  }

  /// The operation element of a request's body
  static func body(of request: URLRequest) throws -> DODPXMLElement {
    let root = try DODPXMLReader.root(of: request.httpBody ?? Data())
    guard let element = root.child("Body")?.children.first else {
      throw DODPError.malformedResponse(.logOn, reason: "no body")
    }
    return element
  }

  static func operation(of request: URLRequest) -> DODPOperation? {
    let action = request.value(forHTTPHeaderField: "SOAPAction") ?? ""
    return DODPOperation(rawValue: action.trimmingCharacters(in: CharacterSet(charactersIn: "\"/")))
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    guard let operation = Self.operation(of: request) else {
      throw URLError(.badURL)
    }
    let (mustWait, hold): (Bool, TestGate?) = lock.withLock {
      requests.append(request)
      return (gate?.operation == operation, holds[operation])
    }
    if mustWait {
      await waitAtGate()
    }
    await hold?.wait()
    switch listAnswer(for: request, operation: operation) ?? answer(for: operation) {
    case .reply(let data, let status, let headers):
      let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
      return (data, response)
    case .fail(let error):
      throw error
    }
  }

  private func listAnswer(for request: URLRequest, operation: DODPOperation) -> Answer? {
    guard operation == .getContentList, let id = try? Self.body(of: request).childText("id") else {
      return nil
    }
    return lock.withLock { listAnswers[id] }
  }

  private func waitAtGate() async {
    await withCheckedContinuation { continuation in
      let ready: [CheckedContinuation<Void, Never>]? = lock.withLock {
        waiting.append(continuation)
        guard let gate, waiting.count >= gate.count else {
          return nil
        }
        self.gate = nil
        defer { waiting = [] }
        return waiting
      }
      ready?.forEach { $0.resume() }
    }
  }

  private func answer(for operation: DODPOperation) -> Answer {
    lock.withLock {
      if var answers = script[operation], let next = answers.first {
        if answers.count > 1 {
          answers.removeFirst()
          script[operation] = answers
        }
        return next
      }
      switch operation {
      case .logOn:
        sessions += 1
        return .reply(DODPFixtures.result(.logOn, "true"), headers: ["Set-Cookie": "PHPSESSID=s\(sessions); path=/"])
      case .getServiceAttributes:
        return .reply(DODPFixtures.celaServiceAttributes)
      case .setReadingSystemAttributes, .logOff, .issueContent, .returnContent:
        return .reply(DODPFixtures.result(operation, "true"))
      case .getContentList, .getContentMetadata, .getContentResources, .getQuestions:
        return .fail(URLError(.resourceUnavailable))
      }
    }
  }
}
