//
//  IntegrationLibraryTab.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// One tab of a media server's library (Jellyfin's and Audiobookshelf's): its own navigation stack with
/// the shared toolbar on the stack's root, and the tab bar hidden while editing or below the root.
/// `root` is the tab's first screen with its destinations.
struct IntegrationLibraryTab<Root: View>: View {
  @ObservedObject var navigation: BPNavigation
  @Binding var isEditing: Bool
  @Binding var showConnectionDetails: Bool
  var onSwitchLibrary: (() -> Void)?
  let tint: Color
  @ViewBuilder let root: () -> Root

  /// Closes the library's sheet, back to the Media Servers list it was opened from. Read here, outside
  /// the stack, so it never just pops a level
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack(path: $navigation.path) {
      root()
        .toolbar {
          IntegrationLibraryToolbar(
            onBack: { dismiss() },
            onConnectionDetails: { showConnectionDetails = true },
            onSwitchLibrary: onSwitchLibrary,
            tint: tint
          )
        }
    }
    .environment(\.tabEditing, $isEditing)
    .toolbar((isEditing || !navigation.path.isEmpty) ? .hidden : .visible, for: .tabBar)
    .tint(tint)
  }
}
