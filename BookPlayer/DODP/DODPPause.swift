//
//  DODPPause.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// A wait before asking a DAISY Online service again (fork). Passed in, so tests never wait for real
typealias DODPPause = @Sendable (Duration) async throws -> Void

enum DODPPauses {
  /// The real wait. It ends early with CancellationError when its task is cancelled
  static let real: DODPPause = { try await Task.sleep(for: $0) }
}
