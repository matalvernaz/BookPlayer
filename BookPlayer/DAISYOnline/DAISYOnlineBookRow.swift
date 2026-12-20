//
//  DAISYOnlineBookRow.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// One book in a DAISY Online list (fork): its title, then its authors and reader once its metadata has
/// come
struct DAISYOnlineBookRow: View {
  let book: DAISYOnlineBookRef
  let metadata: DODPContentMetadata?

  @EnvironmentObject private var theme: ThemeViewModel

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(metadata?.title ?? book.title)
        .bpFont(.body)
        .foregroundStyle(theme.primaryColor)
      Text(Self.subtitle(metadata: metadata, isNew: book.isNew))
        .bpFont(.caption)
        .foregroundStyle(theme.secondaryColor)
    }
    .accessibilityElement(children: .combine)
  }

  /// The authors, who reads it when the library says, and "New" for a book lent but not issued yet. The
  /// reader is named as the library names them, a synthetic voice's name included: that's how a reader
  /// tells a human narration from a synthetic one. Empty until the metadata comes
  static func subtitle(metadata: DODPContentMetadata?, isNew: Bool) -> String {
    var parts = metadata?.creators ?? []
    if let narrators = metadata?.narrators, !narrators.isEmpty {
      parts.append(String(format: "daisy_online_read_by".localized, narrators.joined(separator: ", ")))
    }
    if isNew {
      parts.append("daisy_online_new_book".localized)
    }
    return parts.joined(separator: ", ")
  }
}
