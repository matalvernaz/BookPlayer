//
//  DAISYMarkup.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// A forgiving reader for the markup files in DAISY books (fork): ncc.html, SMIL, OPF and NCX.
/// XMLParser stops at the first thing it doesn't like, and real DAISY 2.02 books are full of those:
/// uppercase tags, attributes without quotes or values, a DOCTYPE with an internal subset, HTML entities,
/// end tags that don't match. Browsers and the DAISY players we read don't stop, so neither does this.
/// What it keeps: elements (names lowercased, any namespace prefix dropped for matching), attributes, text,
/// and document order. What it ignores: comments, processing instructions, declarations, script and style
/// content. It never throws; the worst input gives a document with fewer elements.
enum DAISYMarkup {
  static func parse(data: Data) -> DAISYMarkupDocument {
    parse(DAISYTextDecoder.decode(data))
  }

  static func parse(_ text: String) -> DAISYMarkupDocument {
    var reader = Reader(bytes: Array(text.utf8))
    return reader.read()
  }

  /// HTML's elements that never have content, so a missing end tag doesn't swallow what follows
  static let voidElements: Set<String> = [
    "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr",
  ]

  /// Elements whose content is raw text that may hold "<", skipped whole
  static let rawTextElements: Set<String> = ["script", "style"]

  /// The tokenizer. It works on UTF-8 bytes: everything that means something in markup is ASCII, and text
  /// is sliced out whole and turned back into a string, so other characters pass through untouched.
  private struct Reader {
    let bytes: [UInt8]
    var index = 0
    let root = DAISYMarkupElement(name: "#document", attributes: [])
    var stack: [DAISYMarkupElement] = []

    init(bytes: [UInt8]) {
      self.bytes = bytes
    }

    mutating func read() -> DAISYMarkupDocument {
      stack = [root]
      var textStart = 0

      while index < bytes.count {
        guard bytes[index] == DAISYASCII.lessThan else {
          index += 1
          continue
        }

        // Work out what this "<" starts before giving up the text in front of it
        let tagStart = index
        let kind = constructKind(at: index)
        if kind == .literal {
          index += 1
          continue
        }

        appendText(from: textStart, to: tagStart)

        switch kind {
        case .comment:
          skipComment()
        case .cdata:
          readCDATA()
        case .declaration:
          skipDeclaration()
        case .processingInstruction:
          skipProcessingInstruction()
        case .endTag:
          readEndTag()
        case .startTag:
          readStartTag()
        case .literal:
          break
        }
        textStart = index
      }

      appendText(from: textStart, to: bytes.count)
      return DAISYMarkupDocument(root: root)
    }

    private enum ConstructKind {
      case comment, cdata, declaration, processingInstruction, endTag, startTag, literal
    }

    private func constructKind(at position: Int) -> ConstructKind {
      if hasPrefix("<!--", at: position) {
        return .comment
      }
      if hasPrefix("<![CDATA[", at: position, ignoringCase: true) {
        return .cdata
      }
      if hasPrefix("<!", at: position) {
        return .declaration
      }
      if hasPrefix("<?", at: position) {
        return .processingInstruction
      }
      if hasPrefix("</", at: position), position + 2 < bytes.count, DAISYASCII.isNameStart(bytes[position + 2]) {
        return .endTag
      }
      if position + 1 < bytes.count, DAISYASCII.isNameStart(bytes[position + 1]) {
        return .startTag
      }
      // A "<" that starts nothing ("a < b", "</ >") is just text
      return .literal
    }

    private func hasPrefix(_ prefix: String, at position: Int, ignoringCase: Bool = false) -> Bool {
      let prefixBytes = Array(prefix.utf8)
      guard position + prefixBytes.count <= bytes.count else {
        return false
      }
      for (offset, expected) in prefixBytes.enumerated() {
        let actual = bytes[position + offset]
        if ignoringCase {
          guard DAISYASCII.lowercased(actual) == DAISYASCII.lowercased(expected) else {
            return false
          }
        } else {
          guard actual == expected else {
            return false
          }
        }
      }
      return true
    }

    /// Where `terminator` next starts at or after `position`, or nil
    private func find(_ terminator: String, from position: Int, ignoringCase: Bool = false) -> Int? {
      var candidate = position
      while candidate < bytes.count {
        if hasPrefix(terminator, at: candidate, ignoringCase: ignoringCase) {
          return candidate
        }
        candidate += 1
      }
      return nil
    }

    private mutating func appendText(from start: Int, to end: Int) {
      guard end > start, let current = stack.last else {
        return
      }
      let text = DAISYMarkupEntities.decode(bytes[start..<end])
      current.appendChild(.text(text))
    }

    private mutating func skipComment() {
      // An unterminated comment runs to the end of the file, as in a browser
      if let end = find("-->", from: index + 4) {
        index = end + 3
      } else {
        index = bytes.count
      }
    }

    private mutating func readCDATA() {
      let contentStart = index + 9
      let contentEnd = find("]]>", from: contentStart) ?? bytes.count
      if contentEnd > contentStart, let current = stack.last {
        // CDATA content is literal: no entities to decode
        current.appendChild(.text(String(decoding: bytes[contentStart..<contentEnd], as: UTF8.self)))
      }
      index = min(contentEnd + 3, bytes.count)
    }

    /// <!DOCTYPE ...>, including an internal subset in brackets whose declarations hold ">" of their own
    private mutating func skipDeclaration() {
      var position = index + 2
      var bracketDepth = 0
      var quote: UInt8?
      while position < bytes.count {
        let byte = bytes[position]
        if let openQuote = quote {
          if byte == openQuote {
            quote = nil
          }
        } else if byte == DAISYASCII.doubleQuote || byte == DAISYASCII.singleQuote {
          quote = byte
        } else if byte == DAISYASCII.openBracket {
          bracketDepth += 1
        } else if byte == DAISYASCII.closeBracket {
          bracketDepth = max(0, bracketDepth - 1)
        } else if byte == DAISYASCII.greaterThan && bracketDepth == 0 {
          index = position + 1
          return
        }
        position += 1
      }
      index = bytes.count
    }

    private mutating func skipProcessingInstruction() {
      if let end = find("?>", from: index + 2) {
        index = end + 2
      } else if let end = find(">", from: index + 2) {
        // HTML ends a processing instruction at the first ">"
        index = end + 1
      } else {
        index = bytes.count
      }
    }

    private mutating func readName() -> String {
      let nameStart = index
      while index < bytes.count, DAISYASCII.isNameCharacter(bytes[index]) {
        index += 1
      }
      return DAISYASCII.lowercasedString(bytes[nameStart..<index])
    }

    private mutating func skipWhitespace() {
      while index < bytes.count, DAISYASCII.isWhitespace(bytes[index]) {
        index += 1
      }
    }

    private mutating func readEndTag() {
      index += 2
      let name = readName()
      // Anything up to ">" is ignored, attributes on an end tag included
      if let end = find(">", from: index) {
        index = end + 1
      } else {
        index = bytes.count
      }

      // Close the nearest open element with this name, and everything left open inside it. An end tag
      // with nothing open to match is a stray, and ignored. The document root is never closed.
      let localName = DAISYMarkupElement.localName(of: name)
      if let match = stack.lastIndex(where: { $0.name == name }), match > 0 {
        stack.removeSubrange(match...)
      } else if let match = stack.lastIndex(where: { $0.localName == localName }), match > 0 {
        stack.removeSubrange(match...)
      }
    }

    private mutating func readStartTag() {
      index += 1
      let name = readName()
      var attributes: [DAISYMarkupAttribute] = []
      var selfClosing = false
      var pendingSlash = false

      attributeLoop: while index < bytes.count {
        skipWhitespace()
        guard index < bytes.count else {
          break
        }
        let byte = bytes[index]

        if byte == DAISYASCII.greaterThan {
          index += 1
          selfClosing = pendingSlash
          break attributeLoop
        }
        if byte == DAISYASCII.slash {
          index += 1
          pendingSlash = true
          continue
        }
        pendingSlash = false

        guard let attributeName = readAttributeName() else {
          // A stray "=" with no name: skip it
          index += 1
          continue
        }

        skipWhitespace()
        var value = ""
        if index < bytes.count, bytes[index] == DAISYASCII.equals {
          index += 1
          skipWhitespace()
          let (readValue, endsWithSlash) = readAttributeValue()
          value = readValue
          pendingSlash = endsWithSlash
        }

        // The first of two same-named attributes wins, as in a browser
        if !attributes.contains(where: { $0.name == attributeName }) {
          attributes.append(DAISYMarkupAttribute(name: attributeName, value: value))
        }
      }

      let element = DAISYMarkupElement(name: name, attributes: attributes)
      stack.last?.appendChild(.element(element))

      if DAISYMarkup.rawTextElements.contains(element.localName) && !selfClosing {
        skipRawText(of: element)
        return
      }

      if !selfClosing && !DAISYMarkup.voidElements.contains(element.localName) {
        stack.append(element)
      }
    }

    /// An attribute name runs to whitespace, "=", ">" or "/". Nil when there's none before one of those
    private mutating func readAttributeName() -> String? {
      let attributeStart = index
      while index < bytes.count {
        let current = bytes[index]
        if DAISYASCII.isWhitespace(current) || current == DAISYASCII.equals || current == DAISYASCII.greaterThan || current == DAISYASCII.slash {
          break
        }
        index += 1
      }
      guard index > attributeStart else {
        return nil
      }
      return DAISYASCII.lowercasedString(bytes[attributeStart..<index])
    }

    /// Script and style content isn't markup: skips it and its end tag whole
    private mutating func skipRawText(of element: DAISYMarkupElement) {
      if let end = find("</" + element.localName, from: index, ignoringCase: true) {
        index = end
        readEndTag()
      } else {
        index = bytes.count
      }
    }

    /// A quoted or bare value. A bare value written right against "/>" (`content=x/>`) gives up the slash,
    /// which closes the tag: XML tools never write bare values, so a slash there is the tag's own.
    private mutating func readAttributeValue() -> (String, Bool) {
      guard index < bytes.count else {
        return ("", false)
      }
      let first = bytes[index]
      if first == DAISYASCII.doubleQuote || first == DAISYASCII.singleQuote {
        let valueStart = index + 1
        var position = valueStart
        while position < bytes.count, bytes[position] != first {
          position += 1
        }
        if position < bytes.count {
          // A "<" inside means the real closing quote is missing and this one belongs to a later tag
          // (`href="a.smil#x>Link</a><h1 id="next">`). "<" can't appear in an XML attribute and almost
          // never does in HTML, so the value ends at the tag's ">" instead, as the author meant.
          if let lessThan = bytes[valueStart..<position].firstIndex(of: DAISYASCII.lessThan),
             let tagEnd = bytes[valueStart..<lessThan].firstIndex(of: DAISYASCII.greaterThan) {
            index = tagEnd
            return (DAISYMarkupEntities.decode(bytes[valueStart..<tagEnd]), false)
          }
          index = position + 1
          return (DAISYMarkupEntities.decode(bytes[valueStart..<position]), false)
        }
        // No closing quote anywhere: take the value up to the end of the tag instead of the whole file
        let tagEnd = find(">", from: valueStart) ?? bytes.count
        index = tagEnd
        return (DAISYMarkupEntities.decode(bytes[valueStart..<tagEnd]), false)
      }

      let valueStart = index
      while index < bytes.count, !DAISYASCII.isWhitespace(bytes[index]), bytes[index] != DAISYASCII.greaterThan {
        index += 1
      }
      var valueEnd = index
      var endsWithSlash = false
      if valueEnd > valueStart, bytes[valueEnd - 1] == DAISYASCII.slash, index < bytes.count, bytes[index] == DAISYASCII.greaterThan {
        valueEnd -= 1
        endsWithSlash = true
      }
      return (DAISYMarkupEntities.decode(bytes[valueStart..<valueEnd]), endsWithSlash)
    }
  }
}
