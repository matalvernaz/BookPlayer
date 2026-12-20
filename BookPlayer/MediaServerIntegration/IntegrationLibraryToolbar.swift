//
//  IntegrationLibraryToolbar.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The toolbar at the top of a media server's library. Back returns to the Media Servers list the
/// library was opened from, and Connection Details and Switch Library are buttons of their own,
/// so each one says what it does instead of sitting in an unnamed menu.
struct IntegrationLibraryToolbar: ToolbarContent {
  /// Dismisses the library, which lands on the Media Servers list it was opened from
  let onBack: () -> Void
  /// Nil hides the button, for a library with no signed-in account to show
  let onConnectionDetails: (() -> Void)?
  /// Nil when there's only one library on the server
  var onSwitchLibrary: (() -> Void)?
  /// The toolbar's own items don't follow the theme's tint on every iOS version, so they're given it
  let tint: Color

  var body: some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
      Button(action: onBack) {
        Label("back_button".localized, systemImage: "chevron.backward")
          .foregroundStyle(tint)
      }
    }
    if let onSwitchLibrary {
      ToolbarItem(placement: .topBarTrailing) {
        Button(action: onSwitchLibrary) {
          Label("integration_switch_library_button".localized, systemImage: "building.columns")
            .foregroundStyle(tint)
        }
      }
    }
    if let onConnectionDetails {
      ToolbarItem(placement: .topBarTrailing) {
        Button(action: onConnectionDetails) {
          Label("integration_connection_details_title".localized, systemImage: "info.circle")
            .foregroundStyle(tint)
        }
      }
    }
  }
}
