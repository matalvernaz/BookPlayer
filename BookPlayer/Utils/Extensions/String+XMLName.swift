//
//  String+XMLName.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

extension String {
  /// An XML name without its namespace prefix: "dc:title" is "title", "title" stays as it is (fork: the DAISY
  /// book and DAISY Online readers)
  var xmlLocalName: String {
    guard let colon = lastIndex(of: ":") else {
      return self
    }
    return String(self[index(after: colon)...])
  }
}
