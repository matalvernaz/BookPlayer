//
//  DODPLogDescription.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// An error whose own description is safe to log: it holds no server words, address or name (fork)
protocol DODPLogSafeError: Error {}

/// What a log may say about a DAISY Online failure (fork): the kind of error, the operation and a code.
/// Never a service's own words, which can quote anything, and never an address: a book's file
/// address can carry the reader's name and password, and a URLError keeps the address it failed on.
enum DODPLogDescription {
  static func of(_ error: Error) -> String {
    switch error {
    case let error as DODPError:
      return of(error)
    case let error as URLError:
      return "URLError(\(error.code.rawValue))"
    case is CancellationError:
      return "cancelled"
    case let error as DODPLogSafeError:
      return String(describing: error)
    default:
      return String(reflecting: type(of: error))
    }
  }

  private static func of(_ error: DODPError) -> String {
    switch error {
    case .fault(let operation, let fault):
      return "fault(\(operation.rawValue), \(fault.kind?.rawValue ?? "unplaced"))"
    case .malformedResponse(let operation, let reason):
      // Reasons are this app's own words (`DODPResponseReader`), naming at most an element
      return "malformedResponse(\(operation.rawValue), \(reason))"
    case .httpStatus(let operation, let status):
      return "httpStatus(\(operation.rawValue), \(status))"
    case .redirected(let operation):
      return "redirected(\(operation.rawValue))"
    case .insecureAddress:
      return "insecureAddress"
    case .signInRefused:
      return "signInRefused"
    case .readingSystemRefused:
      return "readingSystemRefused"
    case .refused(let operation):
      return "refused(\(operation.rawValue))"
    case .transport(let operation, let code):
      return "transport(\(operation.rawValue), \(code.rawValue))"
    }
  }
}
