//
//  DAISYOnlineErrorMessage.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// What a reader is told when a call to a DAISY Online library fails (fork)
enum DAISYOnlineErrorMessage {
  static func text(for error: Error) -> String {
    guard let error = error as? DODPError else {
      return error.localizedDescription
    }
    switch error {
    case .signInRefused:
      return "integration_error_unauthorized".localized
    case .insecureAddress:
      return "daisy_online_error_insecure_address".localized
    case .readingSystemRefused:
      return "daisy_online_error_app_refused".localized
    case .transport(_, let code):
      return URLError(code).localizedDescription
    case .fault(_, let fault):
      // A library's fault words are written for people (CELA: "The title is being processed and will be
      // available in your bookshelf shortly..."), so they're shown as they came
      return Self.words(of: fault) ?? "daisy_online_error_library".localized
    case .refused(.issueContent):
      return "daisy_online_error_borrow_refused".localized
    case .refused, .malformedResponse, .httpStatus, .redirected:
      return "daisy_online_error_library".localized
    }
  }

  private static func words(of fault: DODPFault) -> String? {
    guard let words = fault.faultString?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else {
      return nil
    }
    return words
  }
}
