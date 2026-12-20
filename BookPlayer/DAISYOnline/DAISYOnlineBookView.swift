//
//  DAISYOnlineBookView.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// One book at a DAISY Online library (fork): its details, then Borrow for a book found by a search, or
/// Download and Return for one on the bookshelf. Draws and forwards; `DAISYOnlineBookViewModel` decides.
struct DAISYOnlineBookView: View {
  @StateObject var viewModel: DAISYOnlineBookViewModel

  @EnvironmentObject private var theme: ThemeViewModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Form {
      detailsSection
      DAISYOnlineBookActionsSection(viewModel: viewModel)
      descriptionSection
    }
    .applyListStyle(with: theme, background: theme.systemBackgroundColor)
    .navigationTitle(viewModel.title)
    .navigationBarTitleDisplayMode(.inline)
    .task { await viewModel.load() }
    .alert(
      viewModel.notice?.title ?? "",
      isPresented: .init(
        get: { viewModel.notice != nil },
        set: { if !$0 { viewModel.notice = nil } }
      ),
      actions: {
        // A returned book is off the bookshelf: back to it, which reads itself again
        Button("ok_button".localized, role: .cancel) {
          if viewModel.wasReturned {
            dismiss()
          }
        }
      },
      message: { Text(viewModel.notice?.message ?? "") }
    )
  }

  private var detailsSection: some View {
    ThemedSection {
      Text(viewModel.title)
        .bpFont(.headline)
        .foregroundStyle(theme.primaryColor)
        .accessibilityAddTraits(.isHeader)
      ForEach(detailRows, id: \.self) { row in
        LabeledContent(row.label, value: row.value)
          .foregroundStyle(theme.primaryColor)
      }
      if let loadError = viewModel.loadError {
        Text(loadError)
          .foregroundStyle(theme.secondaryColor)
      }
    }
  }

  @ViewBuilder
  private var descriptionSection: some View {
    if let descriptions = viewModel.metadata?.descriptions, !descriptions.isEmpty {
      ThemedSection {
        Text(descriptions.joined(separator: "\n\n"))
          .foregroundStyle(theme.primaryColor)
      }
    }
  }

  private struct DetailRow: Hashable {
    let label: String
    let value: String
  }

  /// The rows the library gave words for, in reading order
  private var detailRows: [DetailRow] {
    guard let metadata = viewModel.metadata else {
      return []
    }
    let rows: [(String, String?)] = [
      ("section_item_author".localized, metadata.creators.isEmpty ? nil : metadata.creators.joined(separator: ", ")),
      ("daisy_online_narrator_label".localized, metadata.narrators.isEmpty ? nil : metadata.narrators.joined(separator: ", ")),
      ("daisy_online_format_label".localized, viewModel.formatName),
      ("sort_by_size_title".localized, viewModel.sizeText),
    ]
    return rows.compactMap { label, value in value.map { DetailRow(label: label, value: $0) } }
  }
}
