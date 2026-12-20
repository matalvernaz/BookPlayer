//
//  DAISYOnlineFakeFetcher.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

@testable import BookPlayer

/// Book files for download tests (fork): each address answers with as many bytes as `sizes` says,
/// unless `fails` names it; one `holds` names waits at its gate first. Records every request.
/// `@unchecked Sendable`: guarded by its lock
final class DAISYOnlineFakeFetcher: DAISYOnlineFileFetching, @unchecked Sendable {
  private let lock = NSLock()
  private var requests: [URLRequest] = []
  /// Bytes to answer per file name (the address's last part); anything else answers 1 byte
  var sizes: [String: Int] = [:]
  /// File names answered with this error
  var fails: [String: Error] = [:]
  /// File names whose fetch waits at this gate, then answers as usual
  var holds: [String: TestGate] = [:]

  var sent: [URLRequest] { lock.withLock { requests } }

  func fetch(_ request: URLRequest, to destination: URL) async throws {
    lock.withLock { requests.append(request) }
    let name = request.url?.lastPathComponent ?? ""
    if let gate = lock.withLock({ holds[name] }) {
      await gate.wait()
    }
    if let error = lock.withLock({ fails[name] }) {
      throw error
    }
    let size = lock.withLock { sizes[name] } ?? 1
    try Data(repeating: 7, count: size).write(to: destination)
  }
}
