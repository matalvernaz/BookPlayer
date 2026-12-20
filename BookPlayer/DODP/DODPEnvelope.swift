//
//  DODPEnvelope.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Writes a request as the SOAP 1.1 envelope DODP 1.0 asks for: document/literal, every element in
/// the body in the DAISY Online namespace (its schema is elementFormDefault="qualified"), parameters
/// in the order the schema gives them (fork).
enum DODPEnvelope {
  static func data(for request: DODPRequest) -> Data {
    var writer = DODPXMLWriter()
    writer.raw("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
    let envelope = "\(DODPNamespace.soapEnvelopePrefix):Envelope"
    let body = "\(DODPNamespace.soapEnvelopePrefix):Body"
    writer.open(
      envelope,
      attributes: [
        ("xmlns:\(DODPNamespace.soapEnvelopePrefix)", DODPNamespace.soapEnvelope),
        ("xmlns:\(DODPNamespace.daisyOnlinePrefix)", DODPNamespace.daisyOnline),
      ]
    )
    writer.open(body)
    writer.openDODP(request.operation.rawValue)
    writeParameters(of: request, into: &writer)
    writer.closeDODP(request.operation.rawValue)
    writer.close(body)
    writer.close(envelope)
    return Data(writer.text.utf8)
  }

  private static func writeParameters(of request: DODPRequest, into writer: inout DODPXMLWriter) {
    switch request {
    case .logOn(let username, let password):
      writer.dodpElement("username", username)
      writer.dodpElement("password", password)
    case .logOff, .getServiceAttributes:
      break
    case .setReadingSystemAttributes(let attributes):
      write(attributes, into: &writer)
    case .getContentList(let id, let firstItem, let lastItem):
      writer.dodpElement("id", id)
      writer.dodpElement("firstItem", String(firstItem))
      writer.dodpElement("lastItem", String(lastItem))
    case .getContentMetadata(let contentID), .getContentResources(let contentID), .issueContent(let contentID),
      .returnContent(let contentID):
      writer.dodpElement("contentID", contentID)
    case .getQuestions(let responses):
      writer.openDODP("userResponses")
      for response in responses {
        var attributes = [("questionID", response.questionID)]
        if let value = response.value {
          attributes.append(("value", value))
        }
        writer.emptyDODP("userResponse", attributes: attributes)
      }
      writer.closeDODP("userResponses")
    }
  }

  /// The readingSystemAttributes element, its children in the schema's order
  private static func write(_ attributes: DODPReadingSystemAttributes, into writer: inout DODPXMLWriter) {
    writer.openDODP("readingSystemAttributes")
    writer.dodpElement("manufacturer", attributes.manufacturer)
    writer.dodpElement("model", attributes.model)
    writer.dodpElement("version", attributes.version)
    writer.openDODP("config")
    writer.dodpElement("supportsMultipleSelections", DODPXMLWriter.boolean(false))
    writer.dodpElement("preferredUILanguage", attributes.preferredUILanguage)
    writer.openDODP("supportedContentFormats")
    for format in attributes.supportedContentFormats {
      writer.dodpElement("contentFormat", format)
    }
    writer.closeDODP("supportedContentFormats")
    writer.emptyDODP("supportedContentProtectionFormats")
    writer.openDODP("supportedMimeTypes")
    for type in attributes.supportedMimeTypes {
      writer.emptyDODP("mimeType", attributes: [("type", type)])
    }
    writer.closeDODP("supportedMimeTypes")
    writer.openDODP("supportedInputTypes")
    for type in attributes.supportedInputTypes {
      writer.emptyDODP("input", attributes: [("type", type.rawValue)])
    }
    writer.closeDODP("supportedInputTypes")
    writer.dodpElement("requiresAudioLabels", DODPXMLWriter.boolean(false))
    writer.closeDODP("config")
    writer.closeDODP("readingSystemAttributes")
  }
}

/// Builds XML text a piece at a time, escaping every value (fork)
struct DODPXMLWriter {
  private(set) var text = ""

  mutating func raw(_ markup: String) {
    text += markup
  }

  mutating func open(_ name: String, attributes: [(String, String)] = []) {
    text += "<" + name + Self.attributeText(attributes) + ">"
  }

  mutating func close(_ name: String) {
    text += "</" + name + ">"
  }

  mutating func openDODP(_ name: String, attributes: [(String, String)] = []) {
    open(Self.dodpName(name), attributes: attributes)
  }

  mutating func closeDODP(_ name: String) {
    close(Self.dodpName(name))
  }

  mutating func emptyDODP(_ name: String, attributes: [(String, String)] = []) {
    text += "<" + Self.dodpName(name) + Self.attributeText(attributes) + "/>"
  }

  /// An element in the DAISY Online namespace holding one value
  mutating func dodpElement(_ name: String, _ value: String) {
    openDODP(name)
    text += Self.escaped(value)
    closeDODP(name)
  }

  static func boolean(_ value: Bool) -> String {
    value ? "true" : "false"
  }

  private static func dodpName(_ name: String) -> String {
    DODPNamespace.daisyOnlinePrefix + ":" + name
  }

  private static func attributeText(_ attributes: [(String, String)]) -> String {
    attributes.map { " \($0.0)=\"\(escaped($0.1))\"" }.joined()
  }

  /// `text` made safe inside an element or a quoted attribute. Characters XML 1.0 can't carry at all,
  /// even escaped (most control characters), are left out: a name or a search pasted from somewhere
  /// else may hold one, and sending it would make the whole request unreadable to the service
  static func escaped(_ text: String) -> String {
    var result = ""
    result.reserveCapacity(text.utf8.count)
    for scalar in text.unicodeScalars {
      switch scalar {
      case "&": result += "&amp;"
      case "<": result += "&lt;"
      case ">": result += "&gt;"
      case "\"": result += "&quot;"
      case "'": result += "&apos;"
      default:
        if isAllowedInXML(scalar) {
          result.unicodeScalars.append(scalar)
        }
      }
    }
    return result
  }

  /// XML 1.0's Char production: tab, line feed, carriage return, and everything from space up except
  /// U+FFFE and U+FFFF (Swift strings can't hold the surrogates it also leaves out)
  private static func isAllowedInXML(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x9, 0xA, 0xD: true
    case 0x20...0xFFFD: true
    case 0x10000...0x10FFFF: true
    default: false
    }
  }
}
