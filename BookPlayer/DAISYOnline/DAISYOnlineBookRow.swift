//
//  DAISYOnlineBookRow.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// One book in a DAISY Online list (fork): its title, then its authors once its metadata has come
struct DAISYOnlineBookRow: View {
  let book: DAISYOnlineBookRef
  let metadata: DODPContentMetadata?

  @EnvironmentObject private var theme: ThemeViewModel

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(metadata?.title ?? book.title)
        .bpFont(.body)
        .foregroundStyle(theme.primaryColor)
      Text(subtitle)
        .bpFont(.caption)
        .foregroundStyle(theme.secondaryColor)
    }
    .accessibilityElement(children: .combine)
  }

  /// The authors, and "New" for a book lent but not issued yet. Empty until the metadata comes
  private var subtitle: String {
    var parts = metadata?.creators ?? []
    if book.isNew {
      parts.append("daisy_online_new_book".localized)
    }
    return parts.joined(separator: ", ")
  }
}
