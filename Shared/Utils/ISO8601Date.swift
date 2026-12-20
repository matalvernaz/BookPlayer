//
//  ISO8601Date.swift
//  BookPlayerKit
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Reads the dates servers send as ISO 8601 / XML Schema dateTime text (fork): with or without
/// fractional seconds (Python's `isoformat()` gives either), and with or without a time zone. XML
/// Schema lets a dateTime leave its zone out; one without is read as UTC, the best guess for a server
/// whose clock we can't ask.
public enum ISO8601Date {
  public static func date(from text: String) -> Date? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let date = parse(trimmed) {
      return date
    }
    return parse(trimmed + utcDesignator)
  }

  private static let utcDesignator = "Z"

  private static func parse(_ text: String) -> Date? {
    let withFraction = ISO8601DateFormatter()
    withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = withFraction.date(from: text) {
      return date
    }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: text)
  }
}
