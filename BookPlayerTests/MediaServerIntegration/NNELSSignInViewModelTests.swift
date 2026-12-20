//
//  NNELSSignInViewModelTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
@testable import BookPlayerKit
import XCTest

/// The NNELS sign-in form's rules (fork): a name and a password, nothing else, and every refusal said in
/// words that tell the reader what to do
@MainActor
final class NNELSSignInViewModelTests: XCTestCase {
  private var suiteName: String!
  private var defaults: UserDefaults!
  private var keychain: KeychainServiceMock!
  private var http: HummingbirdHTTPStub!
  private var service: HummingbirdConnectionService!

  private let signedIn = HummingbirdHTTPStub.Reply(status: 200, body: #"{"authenticated": true, "username": "reader"}"#)

  override func setUp() {
    super.setUp()
    suiteName = "NNELSSignInViewModelTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
    keychain = KeychainServiceMock()
    http = HummingbirdHTTPStub()
    service = HummingbirdConnectionService(keychainService: keychain, httpClient: http, defaults: defaults)
    service.setup()
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    service = nil
    http = nil
    keychain = nil
    defaults = nil
    super.tearDown()
  }

  func testItNeedsANameAndAPassword() {
    let viewModel = NNELSSignInViewModel(service: service)

    XCTAssertFalse(viewModel.canSignIn)
    viewModel.credentials.userName = " \n"
    viewModel.credentials.password = "secret"
    XCTAssertFalse(viewModel.canSignIn, "a name of only spaces")
    viewModel.credentials.userName = "reader@example.com"
    XCTAssertTrue(viewModel.canSignIn)
    viewModel.credentials.password = ""
    XCTAssertFalse(viewModel.canSignIn)
  }

  /// Readers sign in with a card number and PIN, not a username
  func testTheFieldsAskForACardNumberAndPIN() {
    let labels = NNELSSignInViewModel(service: service).fieldLabels

    XCTAssertEqual(labels.userName, "nnels_card_number_placeholder".localized)
    XCTAssertEqual(labels.password, "nnels_pin_placeholder".localized)
    XCTAssertNotEqual(labels, .standard)
  }

  func testSigningInSavesTheAccount() async {
    http.replies = [signedIn]
    let viewModel = NNELSSignInViewModel(service: service)
    viewModel.credentials.userName = "reader"
    viewModel.credentials.password = "secret"

    let signedIn = await viewModel.signIn()

    XCTAssertTrue(signedIn)
    XCTAssertNil(viewModel.credentials.errorMessage)
    XCTAssertFalse(viewModel.credentials.isSigningIn)
    XCTAssertEqual(service.connection?.userName, "reader")
    XCTAssertEqual(service.connection?.url, HummingbirdServer.url)
  }

  /// Signing in again fills in the name and updates the same account, whose id the downloaded books name
  func testSigningInAgainKeepsTheAccount() async throws {
    let saved = HummingbirdFixtures.account(id: "home", userName: "reader", password: "old")
    try HummingbirdFixtures.save([saved], active: "home", keychain: keychain, defaults: defaults)
    service.setup()
    http.replies = [signedIn]

    let viewModel = NNELSSignInViewModel(service: service, replacing: saved)
    XCTAssertEqual(viewModel.credentials.userName, "reader")
    XCTAssertEqual(viewModel.credentials.password, "", "the password is typed again")
    viewModel.credentials.password = "new"

    let signedIn = await viewModel.signIn()

    XCTAssertTrue(signedIn)
    XCTAssertEqual(service.connections.map(\.id), ["home"])
    XCTAssertEqual(service.connection?.password, "new")
  }

  /// The sheet closed while the sign-in was out: nothing is saved and no error is raised for a screen
  /// that's gone
  func testACancelledSignInSavesNothingAndSaysNothing() async {
    http.replies = [signedIn]
    let viewModel = NNELSSignInViewModel(service: service)
    viewModel.credentials.userName = "reader"
    viewModel.credentials.password = "secret"

    let signIn = Task { await viewModel.signIn() }
    signIn.cancel()
    let signedIn = await signIn.value

    XCTAssertFalse(signedIn)
    XCTAssertNil(viewModel.credentials.errorMessage)
    XCTAssertTrue(service.connections.isEmpty)
  }

  func testEachRefusalSaysWhatToDo() async {
    let refusals: [(HummingbirdHTTPStub.Reply, HummingbirdSignInError)] = [
      (.init(status: 401, body: ""), .wrongNameOrPassword),
      (.init(status: 429, body: "", headers: ["Retry-After": "120"]), .tooManyTries(waitSeconds: 120)),
      (.init(status: 503, body: ""), .serverBusy),
      (.init(status: 504, body: ""), .libraryUnreachable),
    ]
    for (reply, error) in refusals {
      http.replies = [reply]
      let viewModel = NNELSSignInViewModel(service: service)
      viewModel.credentials.userName = "reader"
      viewModel.credentials.password = "pw"

      let signedIn = await viewModel.signIn()

      XCTAssertFalse(signedIn)
      XCTAssertEqual(viewModel.credentials.errorMessage, error.errorDescription)
      XCTAssertFalse(viewModel.credentials.isSigningIn)
    }
    XCTAssertTrue(service.connections.isEmpty)
  }
}
