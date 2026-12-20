//
//  CredentialsSignInSheet.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// A sign-in form in a sheet of its own (fork): the library's name as the title and a Cancel button
struct CredentialsSignInSheet<Content: View>: View {
  let title: String
  let onCancel: () -> Void
  private let content: Content

  init(title: String, onCancel: @escaping () -> Void, @ViewBuilder content: () -> Content) {
    self.title = title
    self.onCancel = onCancel
    self.content = content()
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("cancel_button".localized, action: onCancel)
          }
        }
    }
  }
}
