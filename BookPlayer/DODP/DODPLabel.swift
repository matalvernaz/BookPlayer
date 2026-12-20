//
//  DODPLabel.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The words a service gives for a menu, a choice, a list or a book (fork). Labels may also point at a
/// recording of the words; this app shows the text and lets the screen reader speak it, so it doesn't
/// ask for those (requiresAudioLabels false).
struct DODPLabel: Equatable, Sendable {
  let text: String
  /// The xml:lang the service gave, so the screen reader can speak the words in their language
  let language: String?

  /// The label inside `element`, or nil when there's none or its text is empty
  init?(element: DODPXMLElement?) {
    guard let element, let text = element.childText("text") else {
      return nil
    }
    self.text = text
    self.language = element.attributes["lang"].flatMap { $0.isEmpty ? nil : $0 }
  }

  init(text: String, language: String? = nil) {
    self.text = text
    self.language = language
  }
}
