//
//  NNELSAccountDetailsView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The saved NNELS account (fork): its card number (or a staff username), signing in again (a new PIN),
/// and logging out. No server address: there's one, built in, and the reader never typed it.
struct NNELSAccountDetailsView: View {
  let service: HummingbirdConnectionService
  let accountID: String

  @EnvironmentObject private var theme: ThemeViewModel

  private var account: HummingbirdConnectionData? {
    service.connections.first { $0.id == accountID }
  }

  var body: some View {
    CredentialsAccountDetailsView(
      isSaved: account != nil,
      logOut: { service.deleteConnection(id: accountID) },
      details: {
        if let account {
          ThemedSection {
            LabeledContent("nnels_card_number_placeholder".localized, value: account.userName)
          } header: {
            Text(HummingbirdServer.libraryName)
              .foregroundStyle(theme.secondaryColor)
          }
        }
      },
      signInAgain: { close in
        NNELSSignInSheet(service: service, replacing: account, onCancel: close, onSignedIn: close)
      }
    )
  }
}
