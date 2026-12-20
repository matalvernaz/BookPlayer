//
//  CredentialsSignInForm.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The name-and-password sign-in form (fork): whatever the library needs first (`leading`), the name and
/// password, a Sign In button that shows it's busy, and an alert when the try fails. Draws and forwards;
/// the `CredentialsSignInModel` decides.
struct CredentialsSignInForm<Model: CredentialsSignInModel, Leading: View>: View {
  @ObservedObject var model: Model
  /// Called once the name and password are taken and the account is saved
  let onSignedIn: () -> Void
  private let leading: Leading

  init(model: Model, onSignedIn: @escaping () -> Void, @ViewBuilder leading: () -> Leading) {
    self.model = model
    self.onSignedIn = onSignedIn
    self.leading = leading()
  }

  @EnvironmentObject private var theme: ThemeViewModel
  /// The sign-in still out, cancelled when the form goes away: a sign-in that answers after Cancel
  /// mustn't save the account or close a sheet that's already gone
  @State private var signInTask: Task<Void, Never>?

  var body: some View {
    Form {
      leading
      IntegrationServerFoundView(
        username: $model.credentials.userName,
        password: $model.credentials.password,
        labels: model.fieldLabels,
        onCommit: signIn
      )
      ThemedSection {
        Button(action: signIn) {
          HStack {
            Text("integration_sign_in_button".localized)
            Spacer()
            ProgressView()
              .opacity(model.credentials.isSigningIn ? 1 : 0)
              .accessibilityHidden(true)
          }
        }
        .disabled(!model.canSignIn)
        .accessibilityValue(
          model.credentials.isSigningIn ? "integration_quick_connect_authenticating_message".localized : ""
        )
      }
    }
    .applyListStyle(with: theme, background: theme.systemBackgroundColor)
    .onDisappear { signInTask?.cancel() }
    .alert(
      "error_title".localized,
      isPresented: .init(
        get: { model.credentials.errorMessage != nil },
        set: { if !$0 { model.credentials.errorMessage = nil } }
      ),
      actions: { Button("ok_button".localized, role: .cancel) {} },
      message: { Text(model.credentials.errorMessage ?? "") }
    )
  }

  private func signIn() {
    guard model.canSignIn else { return }
    signInTask = Task {
      let signedIn = await model.signIn()
      if signedIn && !Task.isCancelled {
        onSignedIn()
      }
    }
  }
}
