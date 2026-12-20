//
//  DODPError.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// The five faults DODP 1.0 defines (fork)
enum DODPFaultKind: String, CaseIterable, Sendable {
  case internalServerError
  case invalidOperation
  case invalidParameter
  case operationNotSupported
  case noActiveSession
}

/// A SOAP fault from a DAISY Online service (fork). `kind` is nil for a fault we couldn't place.
struct DODPFault: Equatable, Sendable {
  let kind: DODPFaultKind?
  /// The service's own words. A reader is shown them (`DAISYOnlineErrorMessage`): CELA writes them for people
  let faultString: String?

  /// Places a fault by its detail element first, then by its words. The specification names the
  /// detail element `<kind>Fault`; KADOS's WSDL names its faults `<operation>_<kind>Fault`, so the
  /// name is matched by its end. Some services send no detail, only words such as "No Active Session"
  init(faultElement: DODPXMLElement) {
    let faultString = faultElement.childText("faultstring")
    self.faultString = faultString
    let detailNames = faultElement.child("detail")?.children.map(\.localName) ?? []
    self.kind = Self.kind(detailNames: detailNames, faultString: faultString)
  }

  init(kind: DODPFaultKind?, faultString: String? = nil) {
    self.kind = kind
    self.faultString = faultString
  }

  private static func kind(detailNames: [String], faultString: String?) -> DODPFaultKind? {
    for name in detailNames {
      let lowered = name.lowercased()
      if let match = DODPFaultKind.allCases.first(where: { lowered.hasSuffix(($0.rawValue + "Fault").lowercased()) }) {
        return match
      }
    }
    guard let faultString else {
      return nil
    }
    let letters = String(faultString.lowercased().unicodeScalars.filter(CharacterSet.letters.contains))
    return DODPFaultKind.allCases.first { letters.contains($0.rawValue.lowercased()) }
  }
}

/// Why a call to a DAISY Online service failed (fork)
enum DODPError: Error, Equatable {
  /// The service answered with a SOAP fault
  case fault(DODPOperation, DODPFault)
  /// The answer wasn't a DAISY Online response this client can read
  case malformedResponse(DODPOperation, reason: String)
  /// An HTTP error with no SOAP fault in it
  case httpStatus(DODPOperation, Int)
  /// The service answered a call with a redirect, which a SOAP call never follows
  case redirected(DODPOperation)
  /// The service's address isn't https, so a password would cross the network readable
  case insecureAddress
  /// logOn answered false: the name or the password is wrong, or the account can't sign in
  case signInRefused
  /// setReadingSystemAttributes answered false: the service won't serve this app
  case readingSystemRefused
  /// issueContent or returnContent answered false
  case refused(DODPOperation)
  /// The connection failed before any answer came: offline, timed out, the host not found
  case transport(DODPOperation, URLError.Code)

  /// The fault's kind, when this is one
  var faultKind: DODPFaultKind? {
    if case .fault(_, let fault) = self {
      return fault.kind
    }
    return nil
  }
}
