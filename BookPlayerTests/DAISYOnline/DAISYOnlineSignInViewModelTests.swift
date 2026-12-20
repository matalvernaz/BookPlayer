//
//  DAISYOnlineSignInViewModelTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import XCTest

/// The DAISY Online sign-in form's rules (fork)
@MainActor
final class DAISYOnlineSignInViewModelTests: XCTestCase {
  private var suiteName: String!
  private var defaults: UserDefaults!
  private var transport: DODPFakeTransport!
  private var service: DAISYOnlineService!

  override func setUp() {
    super.setUp()
    suiteName = "DAISYOnlineSignInViewModelTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
    let transport = DODPFakeTransport()
    self.transport = transport
    service = DAISYOnlineService(
      accounts: DAISYOnlineAccounts(keychainService: KeychainServiceMock(), defaults: defaults),
      readingSystem: DODPFixtures.readingSystem,
      makeTransport: { transport }
    )
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    defaults = nil
    transport = nil
    service = nil
    super.tearDown()
  }

  func testCELAIsOfferedFirstAndNeedsANameAndAPassword() {
    let viewModel = DAISYOnlineSignInViewModel(service: service)

    XCTAssertEqual(viewModel.choice, .known(.cela))
    XCTAssertFalse(viewModel.canSignIn)
    viewModel.credentials.userName = "  "
    viewModel.credentials.password = "secret"
    XCTAssertFalse(viewModel.canSignIn)
    viewModel.credentials.userName = "reader"
    XCTAssertTrue(viewModel.canSignIn)
  }

  /// Only NNELS renames the fields; a DAISY Online library keeps "Username" and "Password"
  func testTheFieldsKeepTheirUsualNames() {
    XCTAssertEqual(DAISYOnlineSignInViewModel(service: service).fieldLabels, .standard)
  }

  func testAnotherLibraryNeedsAnHttpsAddress() {
    let viewModel = DAISYOnlineSignInViewModel(service: service)
    viewModel.choice = .other
    viewModel.credentials.userName = "reader"
    viewModel.credentials.password = "secret"

    XCTAssertFalse(viewModel.isAddressRefused, "nothing typed yet")
    viewModel.address = "http://dodp.example.org/service"
    XCTAssertTrue(viewModel.isAddressRefused)
    XCTAssertFalse(viewModel.canSignIn)

    viewModel.address = "https://dodp.example.org/service"
    XCTAssertFalse(viewModel.isAddressRefused)
    XCTAssertTrue(viewModel.canSignIn)
  }

  func testSigningInAgainFillsInTheLibraryAndName() {
    let known = DAISYOnlineConnectionData(url: DAISYOnlineLibrary.cela.serviceURL, serverName: "CELA", userName: "reader", password: "old")
    let other = DAISYOnlineConnectionData(url: DODPFixtures.serviceURL, serverName: "dodp.example.org", userName: "someone", password: "old")

    let again = DAISYOnlineSignInViewModel(service: service, replacing: known)
    XCTAssertEqual(again.choice, .known(.cela))
    XCTAssertEqual(again.credentials.userName, "reader")
    XCTAssertEqual(again.credentials.password, "", "the password is typed again")

    let elsewhere = DAISYOnlineSignInViewModel(service: service, replacing: other)
    XCTAssertEqual(elsewhere.choice, .other)
    XCTAssertEqual(elsewhere.address, DODPFixtures.serviceURL.absoluteString)
    XCTAssertEqual(elsewhere.credentials.userName, "someone")
  }

  func testARefusedSignInSaysSoInWords() async {
    transport.script(.logOn, .reply(DODPFixtures.result(.logOn, "false")))
    let viewModel = DAISYOnlineSignInViewModel(service: service)
    viewModel.choice = .other
    viewModel.address = DODPFixtures.serviceURL.absoluteString
    viewModel.credentials.userName = "reader"
    viewModel.credentials.password = "wrong"

    let signedIn = await viewModel.signIn()

    XCTAssertFalse(signedIn)
    XCTAssertEqual(viewModel.credentials.errorMessage, "integration_error_unauthorized".localized)
    XCTAssertFalse(viewModel.credentials.isSigningIn)
  }
}
