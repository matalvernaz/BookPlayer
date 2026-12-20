//
//  DODPOperation.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The DAISY Online Delivery Protocol 1.0 operations this client calls (fork). The raw value is the
/// operation's element in the request body, and its answer comes wrapped in `<operation>Response`.
enum DODPOperation: String, CaseIterable, Sendable {
  case logOn
  case logOff
  case getServiceAttributes
  case setReadingSystemAttributes
  case getContentList
  case getContentMetadata
  case getContentResources
  case issueContent
  case returnContent
  case getQuestions

  /// The SOAPAction header, quoted as SOAP 1.1 asks. DODP 1.0's WSDL, and CELA's copy of it, give
  /// every operation as "/<operation>"
  var soapAction: String { "\"/\(rawValue)\"" }

  /// The element the answer comes wrapped in
  var responseElement: String { rawValue + "Response" }

  /// The element holding a plain true or false answer, for the operations that give one
  var resultElement: String { rawValue + "Result" }

  /// Whether this is one of the calls that start a session, which a lost session can't be
  /// recovered from by starting one again
  var startsSession: Bool {
    switch self {
    case .logOn, .getServiceAttributes, .setReadingSystemAttributes:
      true
    case .logOff, .getContentList, .getContentMetadata, .getContentResources, .issueContent, .returnContent,
      .getQuestions:
      false
    }
  }
}

/// The XML namespaces DAISY Online messages use (fork)
enum DODPNamespace {
  static let daisyOnline = "http://www.daisy.org/ns/daisy-online/"
  static let soapEnvelope = "http://schemas.xmlsoap.org/soap/envelope/"
  /// The prefixes our requests use. Any prefix would do; these are the ones KADOS and CELA answer with
  static let daisyOnlinePrefix = "ns1"
  static let soapEnvelopePrefix = "SOAP-ENV"
}
