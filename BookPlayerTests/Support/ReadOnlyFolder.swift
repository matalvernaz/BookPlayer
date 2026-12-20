//
//  ReadOnlyFolder.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// A folder made read-only for a test (fork), so removing anything in it fails as it would on a locked
/// or failing disk. `restore` gives it back its permissions, which the test's cleanup needs to remove it
struct ReadOnlyFolder {
  private static let readOnly = 0o555

  let url: URL
  private let original: Int

  init(_ url: URL) throws {
    self.url = url
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    original = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o755
    try FileManager.default.setAttributes([.posixPermissions: Self.readOnly], ofItemAtPath: url.path)
  }

  func restore() {
    // Nothing to do about a failure here: the folder is in the test's scratch space either way
    try? FileManager.default.setAttributes([.posixPermissions: original], ofItemAtPath: url.path)
  }
}
