//
//  DAISYMarkupDocument.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// A parsed file
final class DAISYMarkupDocument {
  /// A stand-in holding the top-level elements and text, so there's always exactly one root
  let root: DAISYMarkupElement

  init(root: DAISYMarkupElement) {
    self.root = root
  }

  /// The outermost real element (<html>, <smil>, <package>, <ncx>)
  var documentElement: DAISYMarkupElement? {
    root.elementChildren.first
  }

  /// Every element in document order
  lazy var allElements: [DAISYMarkupElement] = root.descendants

  private lazy var elementsByID: [String: DAISYMarkupElement] = {
    var index: [String: DAISYMarkupElement] = [:]
    for element in allElements {
      if let id = element.id, index[id] == nil {
        index[id] = element
      }
    }
    return index
  }()

  private lazy var elementsByLowercasedID: [String: DAISYMarkupElement] = {
    var index: [String: DAISYMarkupElement] = [:]
    for element in allElements {
      if let id = element.id?.lowercased(), index[id] == nil {
        index[id] = element
      }
    }
    return index
  }()

  /// The element with an id. Ids are case-sensitive, but books made by hand sometimes link to "Par_1" for
  /// "par_1", so an exact match comes first and a match ignoring case is the fallback.
  func element(withID id: String) -> DAISYMarkupElement? {
    if let exact = elementsByID[id] {
      return exact
    }
    return elementsByLowercasedID[id.lowercased()]
  }

  func descendants(named localName: String) -> [DAISYMarkupElement] {
    let wanted = localName.lowercased()
    return allElements.filter { $0.localName == wanted }
  }

  func firstElement(named localName: String) -> DAISYMarkupElement? {
    let wanted = localName.lowercased()
    return allElements.first { $0.localName == wanted }
  }
}
