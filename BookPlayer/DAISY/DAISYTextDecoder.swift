//
//  DAISYTextDecoder.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Turns the bytes of a DAISY book's text files (ncc.html, SMIL, OPF, NCX) into a string (fork).
/// Real books are often labelled wrong or not at all: DAISY 2.02 books from the early 2000s are mostly
/// windows-1252, sometimes declared as UTF-8 or ISO-8859-1, sometimes not declared. The order, as
/// browsers and the DAISY players we read do it: a byte order mark, then what the file declares in its
/// first kilobyte (XML declaration, meta charset, ncc:charset), then UTF-8 if the bytes are valid UTF-8,
/// then windows-1252, which can decode anything. A declaration that the bytes contradict (UTF-8 declared,
/// invalid UTF-8 found) loses to the bytes.
enum DAISYTextDecoder {
  /// How far into a file a charset declaration is looked for
  static let declarationWindow = 1024

  static func decode(_ data: Data) -> String {
    let bytes = [UInt8](data)
    let decoded = decodeWithoutCleanup(bytes)
    // A stray byte order mark (some tools write one after re-encoding) would end up in the first label
    if decoded.unicodeScalars.first == "\u{FEFF}" {
      return String(decoded.unicodeScalars.dropFirst())
    }
    return decoded
  }

  private static func decodeWithoutCleanup(_ bytes: [UInt8]) -> String {
    // A byte order mark is the strongest signal there is
    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
      return String(decoding: bytes.dropFirst(3), as: UTF8.self)
    }
    if bytes.starts(with: [0xFE, 0xFF]) {
      return decodeUTF16(Array(bytes.dropFirst(2)), bigEndian: true)
    }
    if bytes.starts(with: [0xFF, 0xFE]) {
      return decodeUTF16(Array(bytes.dropFirst(2)), bigEndian: false)
    }

    // UTF-16 without a mark still starts with "<" next to a zero byte
    if bytes.count >= 2, bytes[0] == 0x00, bytes[1] == 0x3C {
      return decodeUTF16(bytes, bigEndian: true)
    }
    if bytes.count >= 2, bytes[0] == 0x3C, bytes[1] == 0x00 {
      return decodeUTF16(bytes, bigEndian: false)
    }

    let isValidUTF8 = String(validating: bytes, as: UTF8.self) != nil

    if let declared = declaredCharset(in: bytes) {
      if let decoded = decode(bytes, declaredCharset: declared, isValidUTF8: isValidUTF8) {
        return decoded
      }
    }

    if isValidUTF8 {
      return String(decoding: bytes, as: UTF8.self)
    }
    return decodeWindows1252(bytes)
  }

  /// Decodes with a declared charset, or nil when the declaration can't be used
  private static func decode(_ bytes: [UInt8], declaredCharset: String, isValidUTF8: Bool) -> String? {
    let name = declaredCharset.lowercased()

    switch name {
    case "utf-8", "utf8":
      // Declared UTF-8 but the bytes aren't: the declaration is wrong, and these books are nearly always 1252
      return isValidUTF8 ? String(decoding: bytes, as: UTF8.self) : nil
    case "us-ascii", "ascii", "iso-8859-1", "iso8859-1", "latin1", "latin-1", "l1", "windows-1252", "cp1252", "x-cp1252":
      // Browsers read all of these as windows-1252, its superset, and so do we. Plain ASCII that's really
      // UTF-8 (a declaration nobody updated) reads as UTF-8.
      if (name == "us-ascii" || name == "ascii") && isValidUTF8 {
        return String(decoding: bytes, as: UTF8.self)
      }
      return decodeWindows1252(bytes)
    default:
      break
    }

    // Any other charset Foundation knows (ISO-8859-2, Shift_JIS, Big5 and so on, for books in other languages)
    let cfEncoding = CFStringConvertIANACharSetNameToEncoding(declaredCharset as CFString)
    guard cfEncoding != kCFStringEncodingInvalidId else {
      return nil
    }
    let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    return String(data: Data(bytes), encoding: encoding)
  }

  /// The charset a file declares in its first kilobyte: the XML declaration's encoding, an HTML meta
  /// charset, or DAISY 2.02's ncc:charset meta. Read as ASCII, which every declaration is written in.
  static func declaredCharset(in bytes: [UInt8]) -> String? {
    let window = bytes.prefix(declarationWindow).map { $0 < 0x80 ? $0 : 0x20 }
    let head = String(decoding: window, as: UTF8.self)

    // The XML declaration comes first in the file when there is one
    if let value = value(after: "encoding", in: head, onlyBefore: "?>") {
      return value
    }
    // <meta http-equiv="Content-Type" content="text/html; charset=windows-1252"> and <meta charset="...">
    if let value = value(after: "charset", in: head, onlyBefore: nil) {
      return value
    }
    // <meta name="ncc:charset" content="windows-1252"/>, attributes in either order
    if let value = nccCharset(in: head) {
      return value
    }
    return nil
  }

  /// The value following `key` and an equals sign, quoted or not. With `onlyBefore`, the key has to appear
  /// before the first occurrence of that marker (the end of the XML declaration).
  private static func value(after key: String, in head: String, onlyBefore marker: String?) -> String? {
    let lowered = head.lowercased()
    var searchEnd = lowered.endIndex
    if let marker {
      guard lowered.hasPrefix("<?xml") || lowered.drop(while: { $0.isWhitespace }).hasPrefix("<?xml") else {
        return nil
      }
      guard let markerRange = lowered.range(of: marker) else {
        return nil
      }
      searchEnd = markerRange.lowerBound
    }

    var searchStart = lowered.startIndex
    while let keyRange = lowered.range(of: key, range: searchStart..<searchEnd) {
      searchStart = keyRange.upperBound
      var index = keyRange.upperBound
      // Skip spaces, then the equals sign is required
      while index < searchEnd, lowered[index].isWhitespace {
        index = lowered.index(after: index)
      }
      guard index < searchEnd, lowered[index] == "=" else {
        continue
      }
      index = lowered.index(after: index)
      while index < searchEnd, lowered[index].isWhitespace {
        index = lowered.index(after: index)
      }
      let value = readValue(from: index, in: head, end: searchEnd)
      if !value.isEmpty {
        return value
      }
    }
    return nil
  }

  /// A quoted or bare value starting at `index`, read from the original (not lowercased) text
  private static func readValue(from start: String.Index, in head: String, end: String.Index) -> String {
    guard start < end else {
      return ""
    }
    var index = start
    let quote = head[index]
    if quote == "\"" || quote == "'" {
      index = head.index(after: index)
      let valueStart = index
      while index < end, head[index] != quote {
        index = head.index(after: index)
      }
      return String(head[valueStart..<index]).trimmingCharacters(in: .whitespaces)
    }
    let valueStart = index
    while index < end {
      let character = head[index]
      if character.isWhitespace || character == "\"" || character == "'" || character == ";" || character == ">" || character == "/" {
        break
      }
      index = head.index(after: index)
    }
    return String(head[valueStart..<index])
  }

  /// DAISY 2.02's own declaration, <meta name="ncc:charset" content="...">
  private static func nccCharset(in head: String) -> String? {
    let lowered = head.lowercased()
    guard let nameRange = lowered.range(of: "ncc:charset") else {
      return nil
    }
    // The meta tag that holds it: from the last "<" before the name to the next ">"
    guard let tagStart = lowered[..<nameRange.lowerBound].lastIndex(of: "<"),
          let tagEnd = lowered[nameRange.upperBound...].firstIndex(of: ">") else {
      return nil
    }
    let tag = String(head[tagStart..<tagEnd])
    return value(after: "content", in: tag, onlyBefore: nil)
  }

  private static func decodeUTF16(_ bytes: [UInt8], bigEndian: Bool) -> String {
    var units = [UInt16]()
    units.reserveCapacity(bytes.count / 2)
    var index = 0
    while index + 1 < bytes.count {
      let first = UInt16(bytes[index])
      let second = UInt16(bytes[index + 1])
      units.append(bigEndian ? (first << 8 | second) : (second << 8 | first))
      index += 2
    }
    return String(decoding: units, as: UTF16.self)
  }

  /// windows-1252 by table, so the result never depends on what the platform does with its five
  /// unassigned bytes: those map to the matching C1 control, as the WHATWG encoding standard says
  static func decodeWindows1252(_ bytes: [UInt8]) -> String {
    var scalars = String.UnicodeScalarView()
    scalars.reserveCapacity(bytes.count)
    for byte in bytes {
      if byte >= 0x80 && byte <= 0x9F {
        let value = windows1252HighTable[Int(byte - 0x80)]
        scalars.append(Unicode.Scalar(value) ?? "\u{FFFD}")
      } else {
        scalars.append(Unicode.Scalar(byte))
      }
    }
    return String(scalars)
  }

  /// The character windows-1252 puts at a byte from 0x80 to 0x9F. HTML reads numeric references in that
  /// range (&#150;) the same way, so the markup reader uses this too.
  static func windows1252Scalar(forHighByte byte: UInt32) -> Unicode.Scalar? {
    guard byte >= 0x80 && byte <= 0x9F else {
      return nil
    }
    return Unicode.Scalar(windows1252HighTable[Int(byte - 0x80)])
  }

  /// 0x80 to 0x9F in windows-1252
  private static let windows1252HighTable: [UInt32] = [
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
  ]
}
