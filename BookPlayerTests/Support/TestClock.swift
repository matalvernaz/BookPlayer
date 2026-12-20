//
//  TestClock.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// A clock for tests (fork): a fixed time that moves only when the test moves it or the code under test
/// waits on it, each wait recorded. So nothing in a test sleeps for real.
final class TestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var current: Date
  private var recordedWaits = [UInt64]()

  init(start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
    current = start
  }

  var now: Date { lock.withLock { current } }
  /// Every wait asked for, in nanoseconds, in order
  var waits: [UInt64] { lock.withLock { recordedWaits } }

  func wait(_ nanoseconds: UInt64) {
    lock.withLock {
      recordedWaits.append(nanoseconds)
      current = current.addingTimeInterval(Double(nanoseconds) / 1_000_000_000)
    }
  }

  func wait(_ duration: Duration) {
    let (seconds, attoseconds) = duration.components
    wait(UInt64(seconds) * 1_000_000_000 + UInt64(attoseconds / 1_000_000_000))
  }

  func advance(by seconds: TimeInterval) {
    lock.withLock { current = current.addingTimeInterval(seconds) }
  }
}
