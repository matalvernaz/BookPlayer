//
//  DAISYPositionView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI
import UIKit

/// Where playback is in a DAISY book ("Chapter 3, page 42"), and the VoiceOver rotors that move through
/// it (fork): book headings, each level, pages and bookmarks. A flick up or down on a rotor moves playback
/// and VoiceOver reads the new place.
///
/// UIKit, because a rotor here has to do something (move playback) rather than move VoiceOver to another
/// element on screen, which is all SwiftUI's rotors can do. Each move returns this same element as the
/// rotor's result, so VoiceOver stays here and reads it.
struct DAISYPositionView: UIViewRepresentable {
  @ObservedObject var controller: DAISYPlaybackController
  var textColor: UIColor

  func makeUIView(context: Context) -> DAISYPositionLabel {
    let label = DAISYPositionLabel()
    label.numberOfLines = 0
    label.textAlignment = .center
    label.font = UIFont.preferredFont(forTextStyle: .subheadline)
    label.adjustsFontForContentSizeCategory = true
    label.accessibilityHint = "daisy_position_hint".localized
    label.setContentCompressionResistancePriority(.required, for: .vertical)
    return label
  }

  func updateUIView(_ label: DAISYPositionLabel, context: Context) {
    label.controller = controller
    label.textColor = textColor
    label.refresh()
  }

  func sizeThatFits(_ proposal: ProposedViewSize, uiView: DAISYPositionLabel, context: Context) -> CGSize? {
    /// Asked for its ideal size, one line's width
    guard let width = proposal.width, width.isFinite else {
      return uiView.intrinsicContentSize
    }
    let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    return CGSize(width: width, height: ceil(fitting.height))
  }
}

final class DAISYPositionLabel: UILabel {
  weak var controller: DAISYPlaybackController?
  /// The rotors' units, to rebuild them only when the book's units change
  private var rotorUnits: [DAISYPlaybackNavigation.Unit] = []

  /// The text and rotors from the controller: called on every SwiftUI update and right after a rotor move,
  /// before VoiceOver reads the element
  func refresh() {
    let description = controller?.positionDescription ?? ""
    if text != description {
      text = description
    }

    let units = controller?.availableUnits ?? []
    if units != rotorUnits {
      rotorUnits = units
      accessibilityCustomRotors = units.map(makeRotor)
    }
  }

  private func makeRotor(for unit: DAISYPlaybackNavigation.Unit) -> UIAccessibilityCustomRotor {
    UIAccessibilityCustomRotor(name: Self.rotorName(for: unit)) { [weak self] predicate in
      let forward = predicate.searchDirection == .next
      /// VoiceOver asks on the main thread
      return MainActor.assumeIsolated {
        guard let self, let controller = self.controller else {
          return nil
        }
        /// Nothing that way: nil makes VoiceOver say so with its own end-of-list sound
        guard controller.move(by: unit, forward: forward, announces: false) != nil else {
          return nil
        }
        self.refresh()
        return UIAccessibilityCustomRotorItemResult(targetElement: self, targetRange: nil)
      }
    }
  }

  /// Not just "Headings": VoiceOver has its own Headings rotor, for the headings on screen
  static func rotorName(for unit: DAISYPlaybackNavigation.Unit) -> String {
    switch unit {
    case .heading(nil): return "daisy_rotor_headings".localized
    case .heading(let level?): return String.localizedStringWithFormat("daisy_rotor_level".localized, level)
    case .page: return "daisy_unit_pages".localized
    case .bookmark: return "daisy_unit_bookmarks".localized
    }
  }
}
