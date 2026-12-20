//
//  ImportOutcome.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// How an import handed to the library ended (fork). The library sets the operation's completion block
/// itself (`LibraryRootView`), so whoever hands an operation over learns its end through a dependency
/// instead, which runs however the operation ends: finished, failed or cancelled before it started.
enum ImportOutcome {
  /// Everything came in
  case broughtIn
  /// It was cancelled, or something failed to come in. The library shows its failures in its own words
  case notBroughtIn

  /// Hands `operation` over with `send` and waits for it to end
  @MainActor
  static func of(_ operation: ImportOperation, handOver send: () -> Void) async -> ImportOutcome {
    await withCheckedContinuation { continuation in
      let watcher = BlockOperation {
        let broughtIn = !operation.isCancelled && operation.failureMessages.isEmpty
        continuation.resume(returning: broughtIn ? .broughtIn : .notBroughtIn)
      }
      watcher.addDependency(operation)
      OperationQueue.main.addOperation(watcher)
      send()
    }
  }
}
