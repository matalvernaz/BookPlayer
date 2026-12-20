//
//  CredentialsAccountDetailsView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// One saved name-and-password account (fork): what's saved about it (`details`), signing in again with a
/// new password, and logging out. Shared by the libraries that sign in that way (DAISY Online, NNELS).
struct CredentialsAccountDetailsView<Details: View, SignInAgain: View>: View {
  /// Whether the account is still saved: once it's logged out there's nothing to show
  let isSaved: Bool
  let logOut: () async -> Void
  private let details: Details
  /// The sign-in sheet, given the action that closes it
  private let signInAgain: (_ close: @escaping () -> Void) -> SignInAgain

  init(
    isSaved: Bool,
    logOut: @escaping () async -> Void,
    @ViewBuilder details: () -> Details,
    @ViewBuilder signInAgain: @escaping (_ close: @escaping () -> Void) -> SignInAgain
  ) {
    self.isSaved = isSaved
    self.logOut = logOut
    self.details = details()
    self.signInAgain = signInAgain
  }

  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss
  @State private var confirmingLogOut = false
  @State private var signingInAgain = false

  var body: some View {
    Form {
      if isSaved {
        details
        ThemedSection {
          Button("integration_sign_in_button".localized) {
            signingInAgain = true
          }
          Button("logout_title".localized, role: .destructive) {
            confirmingLogOut = true
          }
        }
      }
    }
    .applyListStyle(with: theme, background: theme.systemBackgroundColor)
    .navigationTitle("integration_connection_details_title".localized)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("done_title".localized) { dismiss() }
      }
    }
    .confirmationDialog(
      "logout_title".localized,
      isPresented: $confirmingLogOut,
      titleVisibility: .visible
    ) {
      Button("logout_title".localized, role: .destructive) {
        Task {
          await logOut()
          dismiss()
        }
      }
    } message: {
      Text("integration_log_out_message".localized)
    }
    .sheet(isPresented: $signingInAgain) {
      signInAgain { signingInAgain = false }
        .environmentObject(theme)
    }
  }
}
