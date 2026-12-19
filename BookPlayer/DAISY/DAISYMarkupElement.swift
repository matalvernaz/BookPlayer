//
//  DAISYMarkupElement.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// An attribute, its name lowercased with any prefix kept (`xml:lang`)
struct DAISYMarkupAttribute: Equatable {
  let name: String
  let value: String
}

/// A piece of an element's content, in document order
enum DAISYMarkupNode {
  case element(DAISYMarkupElement)
  case text(String)
}

/// An element in a parsed file. A class so it can know its parent: resolving a link means climbing from
/// the element an id names to the SMIL par around it.
final class DAISYMarkupElement {
  /// Lowercased, prefix kept: "dc:title"
  let name: String
  /// Lowercased, prefix dropped: "title". Formats differ in which prefixes they use, so matching is by this.
  let localName: String
  let attributes: [DAISYMarkupAttribute]
  private(set) var children: [DAISYMarkupNode] = []
  private(set) weak var parent: DAISYMarkupElement?

  init(name: String, attributes: [DAISYMarkupAttribute]) {
    self.name = name
    self.localName = DAISYMarkupElement.localName(of: name)
    self.attributes = attributes
  }

  static func localName(of name: String) -> String {
    guard let colon = name.lastIndex(of: ":") else {
      return name
    }
    return String(name[name.index(after: colon)...])
  }

  /// Only `DAISYMarkup`'s reader builds a tree
  func appendChild(_ node: DAISYMarkupNode) {
    if case .element(let element) = node {
      element.parent = self
    }
    children.append(node)
  }

  /// An attribute's value by name, ignoring case and any prefix: "clipBegin" finds clipbegin and
  /// smil:clipBegin. With several names, the first one present wins.
  func attribute(_ names: String...) -> String? {
    for wanted in names {
      let wantedLocal = wanted.lowercased()
      if let match = attributes.first(where: { $0.name == wantedLocal || DAISYMarkupElement.localName(of: $0.name) == wantedLocal }) {
        return match.value
      }
    }
    return nil
  }

  var id: String? {
    attribute("id")
  }

  /// Direct child elements
  var elementChildren: [DAISYMarkupElement] {
    children.compactMap { node in
      if case .element(let element) = node {
        return element
      }
      return nil
    }
  }

  /// Every element inside this one, in document order
  var descendants: [DAISYMarkupElement] {
    var result: [DAISYMarkupElement] = []
    appendDescendants(to: &result)
    return result
  }

  private func appendDescendants(to result: inout [DAISYMarkupElement]) {
    for child in elementChildren {
      result.append(child)
      child.appendDescendants(to: &result)
    }
  }

  /// Descendants with a local name, in document order
  func descendants(named localName: String) -> [DAISYMarkupElement] {
    let wanted = localName.lowercased()
    return descendants.filter { $0.localName == wanted }
  }

  func firstDescendant(named localName: String) -> DAISYMarkupElement? {
    let wanted = localName.lowercased()
    return descendants.first { $0.localName == wanted }
  }

  func children(named localName: String) -> [DAISYMarkupElement] {
    let wanted = localName.lowercased()
    return elementChildren.filter { $0.localName == wanted }
  }

  /// The nearest enclosing element with a local name, starting with this one
  func ancestorOrSelf(named localName: String) -> DAISYMarkupElement? {
    let wanted = localName.lowercased()
    var current: DAISYMarkupElement? = self
    while let element = current {
      if element.localName == wanted {
        return element
      }
      current = element.parent
    }
    return nil
  }

  /// All the text inside, with runs of whitespace (line breaks, tabs, no-break spaces) made one space
  /// and the ends trimmed. That's how a label reads.
  var text: String {
    var raw = ""
    appendRawText(to: &raw)
    return DAISYMarkupElement.collapseWhitespace(raw)
  }

  private func appendRawText(to result: inout String) {
    for child in children {
      switch child {
      case .text(let text):
        result += text
      case .element(let element):
        // Line breaks between words would otherwise run them together
        if element.localName == "br" {
          result += " "
        }
        element.appendRawText(to: &result)
      }
    }
  }

  static func collapseWhitespace(_ text: String) -> String {
    var result = ""
    var pendingSpace = false
    for scalar in text.unicodeScalars {
      if scalar.properties.isWhitespace || scalar == "\u{00A0}" {
        pendingSpace = !result.isEmpty
        continue
      }
      if pendingSpace {
        result.unicodeScalars.append(" ")
        pendingSpace = false
      }
      result.unicodeScalars.append(scalar)
    }
    return result
  }
}
