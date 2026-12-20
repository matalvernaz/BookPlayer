//
//  MediaServerSourceStoreTestCase.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayerKit
import XCTest

/// Tests of the provenance store (fork): a store over a defaults suite named after the test class, empty
/// as each test starts and wiped after it
class MediaServerSourceStoreTestCase: XCTestCase {
  var userDefaults: UserDefaults!
  var store: MediaServerSourceStore!

  private var suiteName: String { String(describing: type(of: self)) }

  override func setUp() {
    super.setUp()
    userDefaults = UserDefaults(suiteName: suiteName)!
    userDefaults.removePersistentDomain(forName: suiteName)
    store = MediaServerSourceStore(userDefaults: userDefaults)
  }

  override func tearDown() {
    userDefaults.removePersistentDomain(forName: suiteName)
    store = nil
    userDefaults = nil
    super.tearDown()
  }
}
