//
//  DAISYOnlineRootView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The DAISY Online library (fork): the active account's bookshelf, or the sign-in form when no account
/// is saved. Signing in makes the new account active, so its bookshelf follows
struct DAISYOnlineRootView: View {
  let service: DAISYOnlineService

  @Environment(\.daisyOnlineDownloads) private var downloads
  @Environment(\.daisyOnlineLoans) private var loans
  /// Closes the library's sheet, back to the Media Servers list it was opened from
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var theme: ThemeViewModel

  @State private var showAccountDetails = false

  var body: some View {
    NavigationStack {
      content
        .toolbar {
          // No account yet means the sign-in form, which has no details to show
          IntegrationLibraryToolbar(
            onBack: { dismiss() },
            onConnectionDetails: service.accounts.active == nil ? nil : { showAccountDetails = true },
            tint: theme.linkColor
          )
        }
    }
    .tint(theme.linkColor)
    .sheet(isPresented: $showAccountDetails) {
      NavigationStack {
        DAISYOnlineAccountDetailsView(service: service, accountID: service.accounts.active?.id ?? "")
      }
      .environmentObject(theme)
    }
  }

  @ViewBuilder
  private var content: some View {
    if let account = service.accounts.active {
      libraryScreen(for: account)
    } else {
      DAISYOnlineSignInView(service: service) {}
        .navigationTitle(DAISYOnlineLibrary.serviceName)
        .navigationBarTitleDisplayMode(.inline)
    }
  }

  @ViewBuilder
  private func libraryScreen(for account: DAISYOnlineConnectionData) -> some View {
    // A saved account's address is https, which is all that can make this fail
    switch Result(catching: { try service.client(for: account) }) {
    case .success(let client):
      // By client, not account: signing in again keeps the account's id but retires its client, and the
      // bookshelf the screen keeps would go on asking through the retired one
      DAISYOnlineLibraryScreen(account: account, client: client, downloads: downloads, loans: loans)
        .id(client.instanceID)
    case .failure(let error):
      ContentUnavailableView(DAISYOnlineErrorMessage.text(for: error), systemImage: "exclamationmark.triangle")
    }
  }
}
