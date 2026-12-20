//
//  DODPResponseReader.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Opens a DAISY Online answer: the SOAP envelope around it, the fault it may carry, and the plain
/// true or false some operations answer with (fork). Elements are matched by local name.
enum DODPResponseReader {
  /// The `<operation>Response` element of an answer. A fault is thrown whatever the HTTP status (SOAP
  /// 1.1 sends faults as 500); any other answer outside 2xx, or one that isn't this operation's
  /// response, fails.
  static func responseElement(of data: Data, status: Int, operation: DODPOperation) throws -> DODPXMLElement {
    let root: DODPXMLElement
    do {
      root = try DODPXMLReader.root(of: data)
    } catch {
      throw isSuccess(status)
        ? DODPError.malformedResponse(operation, reason: "unreadable XML (\((error as NSError).code))")
        : DODPError.httpStatus(operation, status)
    }

    guard root.localName == "Envelope", let body = root.child("Body") else {
      throw isSuccess(status)
        ? DODPError.malformedResponse(operation, reason: "no SOAP body")
        : DODPError.httpStatus(operation, status)
    }
    if let fault = body.child("Fault") {
      throw DODPError.fault(operation, DODPFault(faultElement: fault))
    }
    guard isSuccess(status) else {
      throw DODPError.httpStatus(operation, status)
    }
    guard let response = body.child(operation.responseElement) else {
      let found = body.children.first?.localName ?? "nothing"
      throw DODPError.malformedResponse(operation, reason: "expected \(operation.responseElement), found \(found)")
    }
    return response
  }

  /// The true or false in `<operation>Result`. Missing or anything else fails: the caller acts on the
  /// answer (signed in, book returned), so a guess either way would be wrong
  static func booleanResult(of response: DODPXMLElement, operation: DODPOperation) throws -> Bool {
    guard let value = boolean(response.childText(operation.resultElement)) else {
      throw DODPError.malformedResponse(operation, reason: "no readable \(operation.resultElement)")
    }
    return value
  }

  /// An xs:boolean: "true", "false", "1" or "0"
  static func boolean(_ text: String?) -> Bool? {
    switch text {
    case "true", "1": true
    case "false", "0": false
    default: nil
    }
  }

  private static let successStatuses = 200..<300

  private static func isSuccess(_ status: Int) -> Bool {
    successStatuses.contains(status)
  }
}
