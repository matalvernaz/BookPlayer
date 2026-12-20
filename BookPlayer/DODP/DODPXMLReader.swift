//
//  DODPXMLReader.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// One element of a DAISY Online response (fork). Names are local names, the namespace prefix
/// dropped: services pick their own prefixes (KADOS answers with ns1 and ns2), so only the local
/// name and the namespace mean anything.
final class DODPXMLElement {
  let localName: String
  let namespaceURI: String?
  /// By local name. Only `xml:lang` among the attributes we read has a prefix, and it reads as "lang"
  let attributes: [String: String]
  private(set) var children: [DODPXMLElement] = []
  /// The text directly inside this element, CDATA included, in document order
  fileprivate(set) var text = ""

  init(localName: String, namespaceURI: String?, attributes: [String: String]) {
    self.localName = localName
    self.namespaceURI = namespaceURI
    self.attributes = attributes
  }

  fileprivate func append(_ child: DODPXMLElement) {
    children.append(child)
  }

  /// The first child with this local name
  func child(_ name: String) -> DODPXMLElement? {
    children.first { $0.localName == name }
  }

  /// Every child with this local name, in document order
  func children(_ name: String) -> [DODPXMLElement] {
    children.filter { $0.localName == name }
  }

  /// The first element with this local name at any depth below this one, depth first
  func descendant(_ name: String) -> DODPXMLElement? {
    for child in children {
      if child.localName == name {
        return child
      }
      if let match = child.descendant(name) {
        return match
      }
    }
    return nil
  }

  var trimmedText: String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// The text of the child with this name, trimmed; nil when there's no such child or it's empty
  func childText(_ name: String) -> String? {
    guard let text = child(name)?.trimmedText, !text.isEmpty else {
      return nil
    }
    return text
  }
}

/// Reads a DAISY Online response strictly (fork). Unlike the DAISY book reader (`DAISYMarkup`), which
/// forgives the broken markup real books are full of, this fails on anything that isn't well-formed
/// XML: a response cut short would otherwise read as a shorter bookshelf or a smaller resource list,
/// and a wrong answer is worse than none. A document type declaration is refused outright: SOAP 1.1
/// forbids one in a message (section 3), and it's how entity expansion attacks get in.
enum DODPXMLReader {
  enum ReadError: Error, Equatable {
    case notWellFormed(line: Int, reason: String)
    case documentTypeDeclaration
    case empty
  }

  static func root(of data: Data) throws -> DODPXMLElement {
    if containsDocumentType(data) {
      throw ReadError.documentTypeDeclaration
    }
    let builder = TreeBuilder()
    let parser = XMLParser(data: data)
    parser.shouldProcessNamespaces = true
    parser.shouldReportNamespacePrefixes = false
    parser.shouldResolveExternalEntities = false
    parser.delegate = builder
    guard parser.parse() else {
      throw ReadError.notWellFormed(
        line: parser.lineNumber,
        reason: parser.parserError?.localizedDescription ?? "unknown"
      )
    }
    guard let root = builder.root else {
      throw ReadError.empty
    }
    return root
  }

  private static let documentTypeMarker = Data("<!DOCTYPE".utf8)

  private static func containsDocumentType(_ data: Data) -> Bool {
    data.range(of: documentTypeMarker) != nil
  }

  /// Builds the element tree as the parser reports it
  private final class TreeBuilder: NSObject, XMLParserDelegate {
    private(set) var root: DODPXMLElement?
    private var stack: [DODPXMLElement] = []

    func parser(
      _ parser: XMLParser,
      didStartElement elementName: String,
      namespaceURI: String?,
      qualifiedName qName: String?,
      attributes attributeDict: [String: String] = [:]
    ) {
      var attributes = [String: String]()
      for (name, value) in attributeDict {
        attributes[name.xmlLocalName] = value
      }
      let element = DODPXMLElement(
        localName: elementName.xmlLocalName,
        namespaceURI: namespaceURI.flatMap { $0.isEmpty ? nil : $0 },
        attributes: attributes
      )
      if let parent = stack.last {
        parent.append(element)
      } else {
        root = element
      }
      stack.append(element)
    }

    func parser(
      _ parser: XMLParser,
      didEndElement elementName: String,
      namespaceURI: String?,
      qualifiedName qName: String?
    ) {
      stack.removeLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
      stack.last?.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
      guard let text = String(data: CDATABlock, encoding: .utf8) else {
        parser.abortParsing()
        return
      }
      stack.last?.text += text
    }
  }
}
