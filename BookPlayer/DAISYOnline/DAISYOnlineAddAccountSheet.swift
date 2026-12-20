//
//  DAISYOnlineAddAccountSheet.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// Adding a DAISY Online account from the Media Servers list (fork)
struct DAISYOnlineAddAccountSheet: View {
  let service: DAISYOnlineService
  /// Called once the account is saved, before the sheet closes
  let onSignedIn: () -> Void

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      DAISYOnlineSignInView(service: service) {
        onSignedIn()
        dismiss()
      }
      .navigationTitle(DAISYOnlineLibrary.serviceName)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("cancel_button".localized) { dismiss() }
        }
      }
    }
  }
}
