//
//  BackgroundKeepAlive.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import UIKit

/// Asks for time to finish work after the app leaves the screen, and gives it back exactly once (fork):
/// on `end()`, or when the time runs out, after `onExpiry` has been told
@MainActor
final class BackgroundKeepAlive {
  private var identifier: UIBackgroundTaskIdentifier = .invalid

  init(name: String, onExpiry: @escaping @MainActor () -> Void) {
    identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
      // UIKit calls the expiration handler on the main thread
      MainActor.assumeIsolated {
        onExpiry()
        self?.end()
      }
    }
  }

  func end() {
    guard identifier != .invalid else {
      return
    }
    UIApplication.shared.endBackgroundTask(identifier)
    identifier = .invalid
  }
}
