//
//  TestGate.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Holds code that waits on it until the test opens it (fork), so a test can act while that code is
/// part-way through: cancel a download as its last file lands, retire a client while a retry pauses.
/// `@unchecked Sendable`: guarded by its lock
final class TestGate: @unchecked Sendable {
  /// How long `waiter()` looks before giving up, so a test whose code never arrives fails, not hangs
  static let arrivalLimit: TimeInterval = 5

  private let lock = NSLock()
  private var waiting: [CheckedContinuation<Void, Never>] = []
  private var isOpen = false

  /// Waits until the gate opens; at once when it's open already
  func wait() async {
    await withCheckedContinuation { continuation in
      let goOn: Bool = lock.withLock {
        if isOpen {
          return true
        }
        waiting.append(continuation)
        return false
      }
      if goOn {
        continuation.resume()
      }
    }
  }

  /// Lets everyone waiting go, and anyone who comes later
  func open() {
    let released: [CheckedContinuation<Void, Never>] = lock.withLock {
      isOpen = true
      defer { waiting = [] }
      return waiting
    }
    released.forEach { $0.resume() }
  }

  /// Whether something has come to wait, looking until `arrivalLimit` passes. Yields while it looks:
  /// what it waits for runs on the test's own actor too
  func waiter() async -> Bool {
    let deadline = Date().addingTimeInterval(Self.arrivalLimit)
    while Date() < deadline {
      if lock.withLock({ !waiting.isEmpty }) {
        return true
      }
      await Task.yield()
    }
    return false
  }
}
