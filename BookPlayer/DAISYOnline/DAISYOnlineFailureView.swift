//
//  DAISYOnlineFailureView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import SwiftUI

/// What a DAISY Online screen shows when the library couldn't be reached, with a way to try again
struct DAISYOnlineFailureView: View {
  let message: String
  let retry: () -> Void

  var body: some View {
    ContentUnavailableView {
      Label(message, systemImage: "exclamationmark.triangle")
    } actions: {
      Button("integration_retry_button".localized, action: retry)
    }
  }
}
