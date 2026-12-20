//
//  DAISYOnlineServiceTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import XCTest

/// DAISY Online accounts (fork): saved only once the library takes the name and password, one session
/// per account, and an account signed in again or removed ends its old session.
@MainActor
final class DAISYOnlineServiceTests: XCTestCase {
  private var suiteName: String!
  private var defaults: UserDefaults!
  private var keychain: KeychainServiceMock!
  private var transport: DODPFakeTransport!

  override func setUp() {
    super.setUp()
    suiteName = "DAISYOnlineServiceTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
    keychain = KeychainServiceMock()
    transport = DODPFakeTransport()
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    defaults = nil
    keychain = nil
    transport = nil
    super.tearDown()
  }

  private func makeService() -> DAISYOnlineService {
    let transport = self.transport!
    let service = DAISYOnlineService(
      accounts: DAISYOnlineAccounts(keychainService: keychain, defaults: defaults),
      readingSystem: DODPFixtures.readingSystem,
      makeTransport: { transport }
    )
    service.setup()
    return service
  }

  private let library = DAISYOnlineLibrary(name: "Example", serviceURL: DODPFixtures.serviceURL)

  func testASignInTheLibraryTakesIsSavedAndMadeActive() async throws {
    let service = makeService()

    let saved = try await service.signIn(to: library, userName: " reader ", password: "secret")

    XCTAssertEqual(transport.operations, [.logOn, .getServiceAttributes, .setReadingSystemAttributes])
    XCTAssertEqual(service.accounts.connections, [saved])
    XCTAssertEqual(service.accounts.active, saved)
    XCTAssertEqual(saved.userName, "reader")
    XCTAssertEqual(saved.serverName, "Example")
    XCTAssertEqual(saved.url, DODPFixtures.serviceURL)
    // Kept, so the next launch finds it
    let reloaded = DAISYOnlineAccounts(keychainService: keychain, defaults: defaults)
    reloaded.reload()
    XCTAssertEqual(reloaded.connections, [saved])
  }

  func testARefusedSignInSavesNothing() async {
    transport.script(.logOn, .reply(DODPFixtures.result(.logOn, "false")))
    let service = makeService()

    do {
      try await service.signIn(to: library, userName: "reader", password: "wrong")
      XCTFail("expected the sign-in to fail")
    } catch {
      XCTAssertEqual(error as? DODPError, .signInRefused)
    }

    XCTAssertTrue(service.accounts.connections.isEmpty)
    let stored: [DAISYOnlineConnectionData]? = try? keychain.get(.daisyOnlineConnection)
    XCTAssertNil(stored)
  }

  /// The sign-in screen closed while the library was still answering: the account isn't saved
  func testASignInCancelledWhileTheLibraryAnswersSavesNothing() async {
    let answering = TestGate()
    transport.hold(.setReadingSystemAttributes, at: answering)
    let service = makeService()
    let library = self.library

    let signIn = Task { try await service.signIn(to: library, userName: "reader", password: "secret") }
    let arrived = await answering.waiter()
    signIn.cancel()
    answering.open()

    XCTAssertTrue(arrived, "the sign-in never reached its last call")
    do {
      _ = try await signIn.value
      XCTFail("a cancelled sign-in finished")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    XCTAssertTrue(service.accounts.connections.isEmpty)
    XCTAssertNil(service.accounts.active)
  }

  func testAnAccountKeepsOneSession() async throws {
    let service = makeService()
    let saved = try await service.signIn(to: library, userName: "reader", password: "secret")

    let first = try service.client(for: saved)
    let second = try service.client(for: saved)

    XCTAssertTrue(first === second)
  }

  func testSigningInAgainReplacesTheAccountAndEndsItsOldSession() async throws {
    let service = makeService()
    let first = try await service.signIn(to: library, userName: "reader", password: "old")

    let second = try await service.signIn(to: library, userName: "reader", password: "new", replacingID: first.id)

    XCTAssertEqual(second.id, first.id)
    XCTAssertEqual(service.accounts.connections.map(\.password), ["new"])
    XCTAssertEqual(transport.sent(.logOff).count, 1)
    XCTAssertEqual(transport.sent(.logOn).count, 2)
  }

  func testRemovingAnAccountForgetsItAndEndsItsSession() async throws {
    let service = makeService()
    let saved = try await service.signIn(to: library, userName: "reader", password: "secret")

    await service.remove(id: saved.id)

    XCTAssertTrue(service.accounts.connections.isEmpty)
    XCTAssertNil(service.accounts.active)
    XCTAssertEqual(transport.sent(.logOff).count, 1)
  }

  /// A download can still hold the removed account's client: it must stop, not sign in again
  func testARemovedAccountsClientNeverSignsInAgain() async throws {
    let service = makeService()
    let saved = try await service.signIn(to: library, userName: "reader", password: "secret")
    let client = try service.client(for: saved)

    await service.remove(id: saved.id)

    do {
      _ = try await client.resources("c1")
      XCTFail("expected the removed account's client to refuse")
    } catch {
      XCTAssertTrue(error is CancellationError, "\(error)")
    }
    XCTAssertEqual(transport.sent(.logOn).count, 1)
  }

  func testSigningInAgainRetiresTheOldClient() async throws {
    let service = makeService()
    let first = try await service.signIn(to: library, userName: "reader", password: "old")
    let oldClient = try service.client(for: first)

    let second = try await service.signIn(to: library, userName: "reader", password: "new", replacingID: first.id)

    let retired = await oldClient.isRetired
    XCTAssertTrue(retired)
    XCTAssertEqual(second.id, first.id, "the same account")
    let newClient = try service.client(for: second)
    XCTAssertNotEqual(newClient.instanceID, oldClient.instanceID, "the library screen is keyed by this, so it's built again")
  }

  func testTheRecordNeverPrintsThePassword() {
    let account = DAISYOnlineConnectionData(url: DODPFixtures.serviceURL, serverName: "Example", userName: "reader", password: "secret")

    XCTAssertFalse(account.debugDescription.contains("secret"))
    XCTAssertFalse(String(describing: account).contains("secret"))
  }
}
