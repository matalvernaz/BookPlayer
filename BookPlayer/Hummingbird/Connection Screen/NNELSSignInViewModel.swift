//
//  NNELSSignInViewModel.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Signing in to NNELS (fork): the reader's library card number and PIN (library staff use an NNELS
/// username and password in the same fields), checked by the built-in Hummingbird server
/// (`HummingbirdServer`). There's no address to type, and no library to pick: NNELS works it out from the
/// card number. The account is saved only once NNELS takes them.
@MainActor
final class NNELSSignInViewModel: CredentialsSignInModel {
  @Published var credentials = CredentialsSignInState()

  private let service: HummingbirdConnectionService
  /// The account being signed in again, when there is one
  private let replacing: HummingbirdConnectionData?

  /// - Parameter replacing: an account to sign in again, whose name is filled in
  init(service: HummingbirdConnectionService, replacing: HummingbirdConnectionData? = nil) {
    self.service = service
    self.replacing = replacing
    self.credentials.userName = replacing?.userName ?? ""
  }

  var fieldLabels: CredentialsFieldLabels {
    CredentialsFieldLabels(
      userName: "nnels_card_number_placeholder".localized,
      password: "nnels_pin_placeholder".localized
    )
  }

  func submit(userName: String, password: String) async throws {
    try await service.signIn(username: userName, password: password, replacingID: replacing?.id)
  }

  /// `HummingbirdSignInError` already says what to do (check the card number and PIN, wait N minutes, try
  /// shortly), and a network failure says what failed
  func message(for error: Error) -> String {
    error.localizedDescription
  }
}
