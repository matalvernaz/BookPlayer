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
  @Environment(\.closeMediaServers) private var closeMediaServers
  @EnvironmentObject private var theme: ThemeViewModel

  @State private var showAccountDetails = false

  var body: some View {
    NavigationStack {
      content
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Menu {
              Button {
                showAccountDetails = true
              } label: {
                Label("integration_connection_details_title".localized, systemImage: "server.rack")
              }
              .disabled(service.accounts.active == nil)
              Button {
                closeMediaServers()
              } label: {
                Label("voiceover_close_button".localized, systemImage: "xmark")
              }
            } label: {
              Image(systemName: "gearshape")
                .foregroundStyle(theme.linkColor)
            }
            .accessibilityLabel("settings_title".localized)
          }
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
