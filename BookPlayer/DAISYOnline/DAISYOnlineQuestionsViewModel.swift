//
//  DAISYOnlineQuestionsViewModel.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import BookPlayerKit
import Foundation

/// Finding books at a DAISY Online library (fork): the library leads, asking questions (a menu to pick
/// from, words to type) until it has a list of books to show or something to say. CELA's first menu is
/// "Search or browse".
@MainActor
final class DAISYOnlineQuestionsViewModel: ObservableObject {
  enum Step: Equatable {
    case loading
    case asking([DODPQuestion])
    /// The answers led to a list of books, by its id
    case results(listID: String)
    /// The library said something and asked nothing more
    case message(String)
    case failed(String)
  }

  @Published private(set) var step: Step = .loading
  /// What's been chosen or typed for each question asked now, by question id
  @Published var typed: [String: String] = [:]
  @Published var chosen: [String: Set<String>] = [:]

  private let client: DODPClient

  init(client: DODPClient) {
    self.client = client
  }

  /// Asks for the library's first menu
  func start() async {
    await ask([DODPUserResponse.mainMenu])
  }

  /// A lone menu that takes one choice is answered as soon as a choice is picked; anything else waits
  /// for Continue
  var answersOnChoice: Bool {
    guard case .asking(let questions) = step, questions.count == 1,
      case .multipleChoice(_, let allowsMultipleSelections) = questions[0].kind
    else {
      return false
    }
    return !allowsMultipleSelections
  }

  /// Whether every question asked now has an answer
  var canContinue: Bool {
    guard case .asking(let questions) = step else {
      return false
    }
    return questions.allSatisfy { !responses(to: $0).isEmpty }
  }

  /// Picks a choice: the only one for a question that takes one, else added or taken away. A lone
  /// one-choice menu is answered at once
  func choose(_ choice: DODPChoice, in question: DODPQuestion) async {
    guard case .multipleChoice(_, let allowsMultipleSelections) = question.kind else {
      return
    }
    var picked = allowsMultipleSelections ? chosen[question.id, default: []] : []
    if allowsMultipleSelections, picked.contains(choice.id) {
      picked.remove(choice.id)
    } else {
      picked.insert(choice.id)
    }
    chosen[question.id] = picked
    if answersOnChoice {
      await answer()
    }
  }

  /// Sends the answers to every question asked now
  func answer() async {
    guard case .asking(let questions) = step, canContinue else {
      return
    }
    await ask(questions.flatMap(responses(to:)))
  }

  /// One response per choice picked, or the words typed. Choices go in the order the library listed them
  private func responses(to question: DODPQuestion) -> [DODPUserResponse] {
    switch question.kind {
    case .multipleChoice(let choices, _):
      let picked = chosen[question.id] ?? []
      return choices.filter { picked.contains($0.id) }.map { DODPUserResponse(questionID: question.id, value: $0.id) }
    case .input:
      let words = typed[question.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return words.isEmpty ? [] : [DODPUserResponse(questionID: question.id, value: words)]
    }
  }

  private func ask(_ responses: [DODPUserResponse]) async {
    step = .loading
    do {
      switch try await client.questions(answering: responses) {
      case .questions(let questions):
        typed = [:]
        chosen = [:]
        step = .asking(questions)
      case .contentList(let id):
        step = .results(listID: id)
      case .message(let label):
        step = .message(label.text)
      }
    } catch {
      step = .failed(DAISYOnlineErrorMessage.text(for: error))
    }
  }
}
