//
//  DAISYNavigationRowView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The player's DAISY controls (fork): previous and next by the chosen unit, "Navigate by" between them,
/// and below them where playback is, which carries the rotors. Shown only for a DAISY book.
struct DAISYNavigationRowView: View {
  @EnvironmentObject private var theme: ThemeViewModel
  @ObservedObject var controller: DAISYPlaybackController

  private var unitBinding: Binding<DAISYPlaybackNavigation.Unit> {
    Binding(
      get: { controller.unit },
      set: { controller.setUnit($0) }
    )
  }

  var body: some View {
    VStack(spacing: 2) {
      HStack(spacing: 0) {
        moveButton(forward: false)

        Menu {
          Picker(selection: unitBinding) {
            ForEach(controller.availableUnits, id: \.self) { unit in
              Text(DAISYPlaybackController.title(of: unit))
                .tag(unit)
            }
          } label: {
            EmptyView()
          }
        } label: {
          HStack(spacing: 4) {
            Text(DAISYPlaybackController.title(of: controller.unit))
              .bpFont(.body)
              .foregroundStyle(theme.primaryColor)
            Image(systemName: "chevron.up.chevron.down")
              .bpFont(.caption)
              .foregroundStyle(theme.secondaryColor)
          }
          .frame(maxWidth: .infinity, minHeight: 44)
          .contentShape(Rectangle())
        }
        .accessibilityLabel("daisy_navigate_by".localized)
        .accessibilityValue(DAISYPlaybackController.title(of: controller.unit))
        .accessibilityAdjustableAction { direction in
          switch direction {
          case .increment:
            controller.cycleUnit(forward: true)
          case .decrement:
            controller.cycleUnit(forward: false)
          @unknown default:
            break
          }
        }

        moveButton(forward: true)
      }

      DAISYPositionView(controller: controller, textColor: UIColor(theme.secondaryColor))
        .frame(maxWidth: .infinity)
    }
    .environment(\.layoutDirection, .leftToRight)
  }

  private func moveButton(forward: Bool) -> some View {
    Button {
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
      if forward {
        controller.next()
      } else {
        controller.previous()
      }
    } label: {
      Image(systemName: forward ? "arrow.forward.to.line" : "arrow.backward.to.line")
        .bpFont(.title)
        .foregroundStyle(theme.primaryColor)
        .frame(width: 48, height: 44)
        .contentShape(Rectangle())
    }
    .accessibilityLabel(DAISYPlaybackController.buttonTitle(for: controller.unit, forward: forward))
  }
}
