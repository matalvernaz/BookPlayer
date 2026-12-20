//
//  DODPCELAAnswersTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// CELA's real answers, read as the app reads them (fork): a search from its main menu, a borrow it
/// takes but answers with a fault, the bookshelf, a book's details and its files.
final class DODPCELAAnswersTests: XCTestCase {
  private func response(_ data: Data, _ operation: DODPOperation, status: Int = 200) throws -> DODPXMLElement {
    try DODPResponseReader.responseElement(of: data, status: status, operation: operation)
  }

  func testCELAsKeywordSearchAsksForWordsThenGivesAList() throws {
    let field = try DODPQuestions(response: response(DODPFixtures.celaKeywordQuestion, .getQuestions))
    XCTAssertEqual(field, .questions([
      DODPQuestion(id: "q1-c1", label: DODPLabel(text: "Search by title or author", language: "en"), kind: .input(types: [.textAlphanumeric])),
    ]))

    let answer = try DODPQuestions(response: response(DODPFixtures.celaSearchAnswer, .getQuestions))
    XCTAssertEqual(answer, .contentList(id: "q1-c1-aliens stole my body"))
  }

  func testCELAsSearchResultsAreEveryEditionByTitle() throws {
    let list = try DODPContentList(response: response(DODPFixtures.celaSearchResults, .getContentList))

    XCTAssertEqual(list.items.count, 7)
    XCTAssertEqual(list.totalItems, 7)
    XCTAssertEqual(list.items.first?.id, "120086-searchRef-D3_AUD_D2P")
    // CELA's labels end in a line break inside the text element
    XCTAssertEqual(list.items.first?.label?.text, "Aliens Stole My Body")
    XCTAssertEqual(list.items[4].label?.text, "Aliens stole my body (A Minstrel Paperback original #Vol. 4)")
  }

  func testABorrowCELAIsStillPreparingIsAFaultWithItsOwnWords() async throws {
    let transport = DODPFakeTransport()
    transport.script(.issueContent, .reply(DODPFixtures.celaBorrowBeingProcessed, status: 500))
    let client = try DODPFixtures.client(transport: transport)

    do {
      try await client.issue("120086-searchRef-D3_AUD_D2P")
      XCTFail("CELA's answer is a fault")
    } catch DODPError.fault(let operation, let fault) {
      XCTAssertEqual(operation, .issueContent)
      XCTAssertEqual(fault.kind, .invalidParameter)
      XCTAssertEqual(
        fault.faultString,
        "The title is being processed and will be available in your bookshelf shortly. Please check your bookshelf in few minutes."
      )
    }
    // invalidParameter is never asked again
    XCTAssertEqual(transport.sent(.issueContent).count, 1)
  }

  func testCELAsBookshelfAndABooksDetails() throws {
    let shelf = try DODPContentList(response: response(DODPFixtures.celaBookshelfBook, .getContentList))
    XCTAssertEqual(shelf.items.map(\.id), ["120086"])
    XCTAssertEqual(shelf.items.first?.label?.text, "Aliens Stole My Body")

    let metadata = try DODPContentMetadata(response: response(DODPFixtures.celaBookMetadata, .getContentMetadata), contentID: "120086")
    XCTAssertEqual(metadata.title, "Aliens Stole My Body")
    XCTAssertEqual(metadata.creators, ["Bruce Coville"])
    XCTAssertEqual(metadata.narrators, [], "an empty narrator isn't a narrator")
    XCTAssertEqual(metadata.format, DODPContentFormat.daisy3)
    XCTAssertEqual(metadata.size, 98_280_845)
    XCTAssertTrue(metadata.requiresReturn)
    XCTAssertFalse(metadata.isProtected)
  }

  func testCELAsBookFilesAreFlatAndOnAnotherHost() throws {
    let list = try DODPResourceList(response: response(DODPFixtures.celaResources, .getContentResources))

    XCTAssertEqual(list.resources.map(\.localURI), [
      "Aliens_Stole_My_Body00001.smil", "Aliens_Stole_My_Body_001.mp3", "Aliens_Stole_My_Body.opf",
    ])
    XCTAssertEqual(list.resources.map(\.mimeType), ["application/smil", "audio/mpeg", "text/xml"])
    XCTAssertEqual(list.totalSize, 19_165 + 2_776_695 + 4_616)
    let hosts = Set(list.resources.compactMap { URL(string: $0.uri)?.host })
    XCTAssertEqual(hosts, ["cnib-test-dodp-storage.s3.ca-central-1.amazonaws.com"])
    XCTAssertNil(list.returnBy)
    XCTAssertNotNil(list.lastModifiedDate)
  }
}
