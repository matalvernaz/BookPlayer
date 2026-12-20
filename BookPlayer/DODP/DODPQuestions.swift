//
//  DODPQuestions.swift
//  BookPlayer
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// One choice in a multiple-choice question (fork)
struct DODPChoice: Equatable, Sendable, Identifiable {
  let id: String
  let label: DODPLabel?
}

/// One question in a service's menus (fork): a list to choose from, or a field to type in
struct DODPQuestion: Equatable, Sendable, Identifiable {
  enum Kind: Equatable, Sendable {
    case multipleChoice(choices: [DODPChoice], allowsMultipleSelections: Bool)
    /// The answer is typed; the service names the kinds of input it takes
    case input(types: [DODPInputType])
  }

  let id: String
  let label: DODPLabel?
  let kind: Kind
}

/// What a service answers getQuestions with (fork): more questions, the content list the answers led
/// to (search results, a category), or words that end the menus ("Your book has been added").
enum DODPQuestions: Equatable, Sendable {
  case questions([DODPQuestion])
  case contentList(id: String)
  case message(DODPLabel)

  init(response: DODPXMLElement) throws {
    guard let questions = response.child("questions") else {
      throw DODPError.malformedResponse(.getQuestions, reason: "no questions")
    }
    if let listID = questions.childText("contentListRef") {
      self = .contentList(id: listID)
      return
    }
    if let label = DODPLabel(element: questions.child("label")) {
      self = .message(label)
      return
    }
    let asked = questions.children.compactMap(Self.question)
    guard !asked.isEmpty else {
      throw DODPError.malformedResponse(.getQuestions, reason: "no question, list or message")
    }
    self = .questions(asked)
  }

  /// A question without an id can't be answered, and a choice without one can't be chosen, so
  /// neither is offered. A question that only takes a recorded answer (AUDIO) isn't offered either:
  /// this app types its answers
  private static func question(_ element: DODPXMLElement) -> DODPQuestion? {
    guard let id = element.attributes["id"], !id.isEmpty else {
      return nil
    }
    let label = DODPLabel(element: element.child("label"))
    switch element.localName {
    case "multipleChoiceQuestion":
      let choices = element.child("choices")?.children("choice").compactMap { choice -> DODPChoice? in
        guard let choiceID = choice.attributes["id"], !choiceID.isEmpty else {
          return nil
        }
        return DODPChoice(id: choiceID, label: DODPLabel(element: choice.child("label")))
      } ?? []
      guard !choices.isEmpty else {
        return nil
      }
      let allowsMultiple = DODPResponseReader.boolean(element.attributes["allowMultipleSelections"]) ?? false
      return DODPQuestion(id: id, label: label, kind: .multipleChoice(choices: choices, allowsMultipleSelections: allowsMultiple))
    case "inputQuestion":
      let types = element.child("inputTypes")?.children("input").compactMap {
        $0.attributes["type"].flatMap(DODPInputType.init(rawValue:))
      } ?? []
      let typeable = types.filter { $0 != .audio }
      guard !typeable.isEmpty else {
        return nil
      }
      return DODPQuestion(id: id, label: label, kind: .input(types: typeable))
    default:
      return nil
    }
  }
}
