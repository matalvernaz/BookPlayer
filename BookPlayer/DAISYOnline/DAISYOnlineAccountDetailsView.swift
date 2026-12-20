//
//  DAISYOnlineAccountDetailsView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// One saved DAISY Online account (fork): its library and name, signing in again (a new password), and
/// logging out
struct DAISYOnlineAccountDetailsView: View {
  let service: DAISYOnlineService
  let accountID: String

  @EnvironmentObject private var theme: ThemeViewModel

  private var account: DAISYOnlineConnectionData? {
    service.accounts.connections.first { $0.id == accountID }
  }

  var body: some View {
    CredentialsAccountDetailsView(
      isSaved: account != nil,
      logOut: { await service.remove(id: accountID) },
      details: {
        if let account {
          ThemedSection {
            LabeledContent("integration_server_name_label".localized, value: account.serverName)
            LabeledContent("integration_server_url_label".localized, value: account.url.absoluteString)
            LabeledContent("integration_username_placeholder".localized, value: account.userName)
          } header: {
            Text("integration_server_section_header".localized)
              .foregroundStyle(theme.secondaryColor)
          }
        }
      },
      signInAgain: { close in
        CredentialsSignInSheet(title: DAISYOnlineLibrary.serviceName, onCancel: close) {
          DAISYOnlineSignInView(service: service, replacing: account, onSignedIn: close)
        }
      }
    )
  }
}
