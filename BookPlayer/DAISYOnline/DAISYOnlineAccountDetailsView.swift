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
  @Environment(\.dismiss) private var dismiss
  @State private var confirmingLogOut = false
  @State private var signingInAgain = false

  private var account: DAISYOnlineConnectionData? {
    service.accounts.connections.first { $0.id == accountID }
  }

  var body: some View {
    Form {
      if let account {
        ThemedSection {
          LabeledContent("integration_server_name_label".localized, value: account.serverName)
          LabeledContent("integration_server_url_label".localized, value: account.url.absoluteString)
          LabeledContent("integration_username_placeholder".localized, value: account.userName)
        } header: {
          Text("integration_server_section_header".localized)
            .foregroundStyle(theme.secondaryColor)
        }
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
          await service.remove(id: accountID)
          dismiss()
        }
      }
    } message: {
      Text("daisy_online_log_out_message".localized)
    }
    .sheet(isPresented: $signingInAgain) {
      NavigationStack {
        DAISYOnlineSignInView(service: service, replacing: account) {
          signingInAgain = false
        }
        .navigationTitle(DAISYOnlineLibrary.serviceName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("cancel_button".localized) { signingInAgain = false }
          }
        }
      }
      .environmentObject(theme)
    }
  }
}
