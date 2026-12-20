//
//  NNELSSignInSheet.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The NNELS sign-in in its own sheet, titled NNELS with a Cancel button (fork). Used for a first
/// sign-in from Media Servers or the NNELS library, and for signing in again.
struct NNELSSignInSheet: View {
  let service: HummingbirdConnectionService
  /// The account being signed in again, whose name is filled in
  var replacing: HummingbirdConnectionData?
  let onCancel: () -> Void
  /// Called once NNELS has taken the card number and PIN and the account is saved
  let onSignedIn: () -> Void

  var body: some View {
    CredentialsSignInSheet(title: HummingbirdServer.libraryName, onCancel: onCancel) {
      NNELSSignInView(service: service, replacing: replacing, onSignedIn: onSignedIn)
    }
  }
}
