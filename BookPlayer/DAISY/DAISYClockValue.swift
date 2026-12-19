//
//  DAISYClockValue.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Reads the time values in DAISY books (fork): SMIL clip times, durations and the total time metas.
/// Real books write them every way the specs allow and a few they don't, so this takes all of them:
/// - full clock `1:02:03.5`, partial clock `02:03.5`
/// - a number with a unit, `3.5s`, `200ms`, `2min`, `1.5h`, with no unit meaning seconds
/// - DAISY 2.02's `npt=` prefix, `npt=12.345s`
/// - a comma for the decimal point, spaces anywhere around the parts
/// - the broken forms in the DAISY 2.02 spec's own examples, `npt=8.345ss`
/// Anything else is nil, which callers treat as missing, never as zero. Two bugs in other players are
/// avoided on purpose: one reads `356ms` as 356 seconds, another drops the fraction of a second.
enum DAISYClockValue {
  static func seconds(from rawValue: String?) -> TimeInterval? {
    guard let rawValue else {
      return nil
    }
    var text = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    text = text.replacingOccurrences(of: ",", with: ".")
    text = text.replacingOccurrences(of: " ", with: "")
    text = text.replacingOccurrences(of: "\t", with: "")

    // SMIL 1.0's normal play time prefix. SMPTE frame times are a different clock we can't convert.
    if text.hasPrefix("npt=") {
      text.removeFirst(4)
    } else if text.hasPrefix("smpte") {
      return nil
    }

    guard !text.isEmpty else {
      return nil
    }

    let result: TimeInterval?
    if text.contains(":") {
      result = clockValue(text)
    } else {
      result = timecount(text)
    }

    // Never negative: a minus sign isn't accepted anywhere above
    guard let result, result.isFinite else {
      return nil
    }
    return result
  }

  /// `hh:mm:ss(.fraction)` or `mm:ss(.fraction)`
  private static func clockValue(_ text: String) -> TimeInterval? {
    var clockText = text
    // A trailing unit on a clock value isn't allowed, but "0:00:05.939s" turns up
    while clockText.hasSuffix("s") {
      clockText.removeLast()
    }

    let parts = clockText.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 2 || parts.count == 3 else {
      return nil
    }

    // Hours and minutes are whole numbers; only the seconds may have a fraction
    let wholeParts = parts.dropLast()
    var total: TimeInterval = 0
    for part in wholeParts {
      guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Double(part) else {
        return nil
      }
      total = total * 60 + value
    }

    guard let secondsPart = parts.last, let seconds = plainNumber(secondsPart) else {
      return nil
    }
    return total * 60 + seconds
  }

  /// A number with an optional unit: h, min, s, ms. No unit means seconds.
  private static func timecount(_ text: String) -> TimeInterval? {
    // Split the number from whatever letters follow it
    let numberEnd = text.firstIndex(where: { !($0.isASCII && ($0.isNumber || $0 == ".")) }) ?? text.endIndex
    let numberText = String(text[..<numberEnd])
    let unit = String(text[numberEnd...])

    guard let value = plainNumber(numberText) else {
      return nil
    }

    switch unit {
    case "", "s", "ss", "sec", "secs":
      return value
    case "ms":
      return value / 1000
    case "min", "mins":
      return value * 60
    case "h", "hr", "hrs":
      return value * 3600
    default:
      return nil
    }
  }

  /// Digits with at most one decimal point and at least one digit, so "." and "1.2.3" are refused
  private static func plainNumber(_ text: String) -> Double? {
    guard !text.isEmpty else {
      return nil
    }
    var sawPoint = false
    var sawDigit = false
    for character in text {
      if character == "." {
        if sawPoint {
          return nil
        }
        sawPoint = true
      } else if character.isASCII && character.isNumber {
        sawDigit = true
      } else {
        return nil
      }
    }
    guard sawDigit else {
      return nil
    }
    // "5." and ".5" are fine in a time value; give Double the digits it wants either side of the point
    var normalized = text
    if normalized.hasPrefix(".") {
      normalized = "0" + normalized
    }
    if normalized.hasSuffix(".") {
      normalized += "0"
    }
    return Double(normalized)
  }
}
