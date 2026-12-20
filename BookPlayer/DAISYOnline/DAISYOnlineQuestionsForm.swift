//
//  DAISYOnlineQuestionsForm.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import SwiftUI

/// The questions a DAISY Online library asks now (fork), one section each: its choices as buttons, or a
/// field for words. Continue sends them, unless a lone menu is answered by its pick
struct DAISYOnlineQuestionsForm: View {
  @ObservedObject var viewModel: DAISYOnlineQuestionsViewModel
  let questions: [DODPQuestion]

  @EnvironmentObject private var theme: ThemeViewModel

  var body: some View {
    Form {
      ForEach(questions) { question in
        ThemedSection {
          answerRows(for: question)
        } header: {
          Text(question.label?.text ?? "")
            .foregroundStyle(theme.secondaryColor)
        }
      }
      if !viewModel.answersOnChoice {
        ThemedSection {
          Button("continue_title".localized) {
            Task { await viewModel.answer() }
          }
          .disabled(!viewModel.canContinue)
        }
      }
    }
    .applyListStyle(with: theme, background: theme.systemBackgroundColor)
  }

  @ViewBuilder
  private func answerRows(for question: DODPQuestion) -> some View {
    switch question.kind {
    case .multipleChoice(let choices, _):
      ForEach(choices) { choice in
        choiceButton(choice, in: question)
      }
    case .input(let types):
      TextField(question.label?.text ?? "", text: typedBinding(for: question.id))
        .keyboardType(types == [.textNumeric] ? .numberPad : .default)
        .submitLabel(.search)
        .autocorrectionDisabled()
        .onSubmit {
          Task { await viewModel.answer() }
        }
    }
  }

  private func choiceButton(_ choice: DODPChoice, in question: DODPQuestion) -> some View {
    let isChosen = viewModel.chosen[question.id]?.contains(choice.id) == true
    return Button {
      Task { await viewModel.choose(choice, in: question) }
    } label: {
      HStack {
        Text(choice.label?.text ?? choice.id)
          .foregroundStyle(theme.primaryColor)
        Spacer()
        Image(systemName: "checkmark")
          .foregroundStyle(theme.linkColor)
          .opacity(isChosen ? 1 : 0)
          .accessibilityHidden(true)
      }
    }
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }

  private func typedBinding(for questionID: String) -> Binding<String> {
    Binding(
      get: { viewModel.typed[questionID] ?? "" },
      set: { viewModel.typed[questionID] = $0 }
    )
  }
}
