//
//  CELASearchRef.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// What a CELA search result's id says about the book (fork). CELA names each result
/// "<book number>-searchRef-<format>", the format being "<DAISY version>_<content>_<delivery>":
/// "D3_AUD_D2P" is DAISY 3 audio, "D2_AUD_D2P" DAISY 2.02 audio, "D3_TXT_D2P" DAISY 3 text. A text
/// version has no audio BookPlayer can play, and its metadata doesn't say so: only the id does.
struct CELASearchRef: Equatable {
  enum Content: String {
    case audio = "AUD"
    case text = "TXT"
  }

  let content: Content

  private static let marker = "-searchRef-"
  private static let formatSeparator: Character = "_"
  /// Where the content sits in the format: after the DAISY version
  private static let contentIndex = 1

  /// Nil for an id that isn't in this form, or names content this doesn't know
  init?(id: String) {
    guard let range = id.range(of: Self.marker) else {
      return nil
    }
    let parts = id[range.upperBound...].split(separator: Self.formatSeparator)
    guard parts.count > Self.contentIndex, let content = Content(rawValue: String(parts[Self.contentIndex])) else {
      return nil
    }
    self.content = content
  }

  /// Whether a listed book is CELA's text-only version, which search and browse leave out. Any other id
  /// is kept: what it holds isn't known
  static func isTextOnly(_ id: String) -> Bool {
    CELASearchRef(id: id)?.content == .text
  }
}
