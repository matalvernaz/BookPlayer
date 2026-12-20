//
//  DAISYOnlineQuestionsViewModelTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

@testable import BookPlayer
import XCTest

/// Finding books by the library's questions (fork), through CELA's own answers of 2026-12-19
@MainActor
final class DAISYOnlineQuestionsViewModelTests: DODPClientTestCase {
  private var viewModel: DAISYOnlineQuestionsViewModel!

  override func setUp() async throws {
    try await super.setUp()
    viewModel = DAISYOnlineQuestionsViewModel(client: client)
  }

  override func tearDown() async throws {
    viewModel = nil
    try await super.tearDown()
  }

  /// Each answer sent, as (question, value) pairs, one list per getQuestions call
  private func sentResponses() throws -> [[String]] {
    try transport.sent(.getQuestions).map { request in
      try DODPFakeTransport.body(of: request).child("userResponses")?.children("userResponse").map {
        [$0.attributes["questionID"], $0.attributes["value"]].compactMap { $0 }.joined(separator: "=")
      } ?? []
    }
  }

  func testCELAsKeywordSearchLeadsToItsResults() async throws {
    transport.script(
      .getQuestions,
      .reply(DODPFixtures.celaMainMenu),
      .reply(DODPFixtures.celaKeywordQuestion),
      .reply(DODPFixtures.celaSearchAnswer)
    )

    await viewModel.start()
    guard case .asking(let menu) = viewModel.step else {
      return XCTFail("expected the main menu, got \(viewModel.step)")
    }
    XCTAssertTrue(viewModel.answersOnChoice, "a lone one-choice menu is answered by its pick")

    guard case .multipleChoice(let choices, _) = menu[0].kind else {
      return XCTFail("expected a menu")
    }
    await viewModel.choose(choices[0], in: menu[0])
    guard case .asking(let field) = viewModel.step else {
      return XCTFail("expected the search field, got \(viewModel.step)")
    }
    XCTAssertFalse(viewModel.answersOnChoice)
    XCTAssertFalse(viewModel.canContinue, "nothing typed yet")

    viewModel.typed[field[0].id] = "  aliens stole my body "
    XCTAssertTrue(viewModel.canContinue)
    await viewModel.answer()

    XCTAssertEqual(viewModel.step, .results(listID: "q1-c1-aliens stole my body"))
    XCTAssertEqual(try sentResponses(), [["default"], ["q1=c1"], ["q1-c1=aliens stole my body"]])
  }

  func testSeveralQuestionsWaitForContinueAndSendEveryAnswerInTheLibrarysOrder() async throws {
    transport.script(.getQuestions, .reply(DODPFixtures.searchQuestions), .reply(DODPFixtures.questionsLeadingToList))
    await viewModel.start()
    guard case .asking(let questions) = viewModel.step,
      let formats = questions.first(where: { $0.id == "q2-3" }),
      case .multipleChoice(let choices, true) = formats.kind
    else {
      return XCTFail("expected the search menu, got \(viewModel.step)")
    }
    XCTAssertEqual(questions.map(\.id), ["q2-1", "q2-3"], "the recorded-answer question isn't offered")
    XCTAssertFalse(viewModel.answersOnChoice)

    await viewModel.choose(choices[1], in: formats)
    await viewModel.choose(choices[0], in: formats)
    await viewModel.choose(choices[1], in: formats)
    await viewModel.choose(choices[1], in: formats)
    XCTAssertEqual(viewModel.chosen["q2-3"], ["c1", "c2"], "a second pick takes a choice away, a third puts it back")
    XCTAssertEqual(transport.sent(.getQuestions).count, 1, "nothing sent before Continue")
    XCTAssertFalse(viewModel.canContinue, "the text question has no answer yet")

    viewModel.typed["q2-1"] = "dune"
    await viewModel.answer()

    XCTAssertEqual(viewModel.step, .results(listID: "search-42"))
    XCTAssertEqual(try sentResponses().last, ["q2-1=dune", "q2-3=c1", "q2-3=c2"])
  }

  func testTheLibrarysWordsEndTheSearch() async {
    transport.script(.getQuestions, .reply(DODPFixtures.questionsEndingWithWords))

    await viewModel.start()

    guard case .message(let words) = viewModel.step else {
      return XCTFail("expected the library's words, got \(viewModel.step)")
    }
    XCTAssertFalse(words.isEmpty)
  }

  func testAFailedQuestionSaysWhy() async {
    transport.script(.getQuestions, .fail(URLError(.timedOut)))

    await viewModel.start()

    XCTAssertEqual(viewModel.step, .failed(URLError(.timedOut).localizedDescription))
  }
}
