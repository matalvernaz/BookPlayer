//
//  NNELSSignInView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The NNELS sign-in form (fork): a line saying which name and password, then the shared form. Draws and
/// forwards; `NNELSSignInViewModel` decides.
struct NNELSSignInView: View {
  @StateObject private var viewModel: NNELSSignInViewModel
  /// Called once NNELS has taken the name and password and the account is saved
  let onSignedIn: () -> Void

  /// - Parameter replacing: an account to sign in again, whose name is filled in
  init(service: HummingbirdConnectionService, replacing: HummingbirdConnectionData? = nil, onSignedIn: @escaping () -> Void) {
    _viewModel = StateObject(wrappedValue: NNELSSignInViewModel(service: service, replacing: replacing))
    self.onSignedIn = onSignedIn
  }

  var body: some View {
    CredentialsSignInForm(model: viewModel, onSignedIn: onSignedIn) {
      ThemedSection {
        Text("nnels_sign_in_message".localized)
      }
    }
  }
}
