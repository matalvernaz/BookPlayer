//
//  DODPClientTestCase.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// Tests that talk to the fake DAISY Online library through one client (fork)
@MainActor
class DODPClientTestCase: XCTestCase {
  var transport: DODPFakeTransport!
  var client: DODPClient!

  override func setUp() async throws {
    try await super.setUp()
    transport = DODPFakeTransport()
    client = try DODPFixtures.client(transport: transport)
  }

  override func tearDown() async throws {
    transport = nil
    client = nil
    try await super.tearDown()
  }
}
