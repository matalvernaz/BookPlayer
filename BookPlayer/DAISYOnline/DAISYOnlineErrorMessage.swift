//
//  DAISYOnlineErrorMessage.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// What a reader is told when a call to a DAISY Online library fails, or a return is refused here (fork)
enum DAISYOnlineErrorMessage {
  static func text(for error: Error) -> String {
    if let words = returnText(for: error) {
      return words
    }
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

  /// Why a return didn't run, when it was refused here rather than by the library
  private static func returnText(for error: Error) -> String? {
    switch error {
    case DAISYOnlineLoans.Refusal.stillBeingAdded:
      return "daisy_online_error_still_adding".localized
    case DAISYOnlineLoans.Refusal.alreadyReturning:
      return "daisy_online_error_already_returning".localized
    case DAISYOnlineLoans.Refusal.kept:
      return "daisy_online_error_kept".localized
    case is DAISYOnlineLoans.CopyNotRemoved:
      return "daisy_online_error_copy_not_removed".localized
    case is DAISYOnlineLoanStatus.IncompleteBookshelf:
      return "daisy_online_error_library".localized
    default:
      return nil
    }
  }

  private static func words(of fault: DODPFault) -> String? {
    guard let words = fault.faultString?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else {
      return nil
    }
    return words
  }
}
