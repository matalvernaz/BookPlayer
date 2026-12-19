//
//  DAISYMarkupEntities.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Character references: &amp; and the other named ones, &#233; and &#xE9;
enum DAISYMarkupEntities {
  /// The longest name we look for, so a stray "&" doesn't make us scan the rest of the file for ";"
  private static let longestReference = 32

  static func decode(_ bytes: ArraySlice<UInt8>) -> String {
    guard bytes.contains(DAISYASCII.ampersand) else {
      return String(decoding: bytes, as: UTF8.self)
    }

    var result = ""
    var runStart = bytes.startIndex
    var position = bytes.startIndex

    while position < bytes.endIndex {
      guard bytes[position] == DAISYASCII.ampersand else {
        position += 1
        continue
      }

      // Find the semicolon that ends the reference, close by
      let searchEnd = min(bytes.endIndex, position + longestReference)
      guard let semicolon = bytes[(position + 1)..<searchEnd].firstIndex(of: DAISYASCII.semicolon),
            let replacement = resolve(bytes[(position + 1)..<semicolon]) else {
        // Not a reference we know: the "&" stays as written
        position += 1
        continue
      }

      result += String(decoding: bytes[runStart..<position], as: UTF8.self)
      result.unicodeScalars.append(replacement)
      position = semicolon + 1
      runStart = position
    }

    result += String(decoding: bytes[runStart..<bytes.endIndex], as: UTF8.self)
    return result
  }

  /// The character a reference's name (between "&" and ";") stands for
  private static func resolve(_ name: ArraySlice<UInt8>) -> Unicode.Scalar? {
    guard let first = name.first else {
      return nil
    }

    if first == DAISYASCII.hash {
      let digits = name.dropFirst()
      var value: UInt32?
      if let marker = digits.first, marker == UInt8(ascii: "x") || marker == UInt8(ascii: "X") {
        value = UInt32(String(decoding: digits.dropFirst(), as: UTF8.self), radix: 16)
      } else {
        value = UInt32(String(decoding: digits, as: UTF8.self), radix: 10)
      }
      guard let value else {
        return nil
      }
      // HTML reads &#150; as windows-1252 does, an en dash, not a control character
      if let mapped = DAISYTextDecoder.windows1252Scalar(forHighByte: value) {
        return mapped
      }
      if value == 0 {
        return "\u{FFFD}"
      }
      return Unicode.Scalar(value) ?? "\u{FFFD}"
    }

    let key = String(decoding: name, as: UTF8.self)
    if let codePoint = DAISYHTMLEntities.codePoints[key] {
      return Unicode.Scalar(codePoint)
    }
    // Names are case-sensitive (&Eacute; isn't &eacute;), but &AMP; and &NBSP; turn up in old files
    if let codePoint = DAISYHTMLEntities.codePoints[key.lowercased()], key.uppercased() == key {
      return Unicode.Scalar(codePoint)
    }
    return nil
  }
}
