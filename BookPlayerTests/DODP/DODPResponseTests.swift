//
//  DODPResponseTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer
import BookPlayerKit

/// Reading DAISY Online answers (fork): faults placed however a service words them, broken or foreign
/// answers refused, and each operation's answer read into its type.
final class DODPResponseTests: XCTestCase {
  private func response(_ data: Data, _ operation: DODPOperation, status: Int = 200) throws -> DODPXMLElement {
    try DODPResponseReader.responseElement(of: data, status: status, operation: operation)
  }

  private func assertThrows(
    _ expected: DODPError,
    _ body: () throws -> Any,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertThrowsError(try body(), file: file, line: line) { error in
      XCTAssertEqual(error as? DODPError, expected, file: file, line: line)
    }
  }

  // MARK: - Envelope and faults

  func testAFaultIsPlacedByItsDetailElement() {
    for kind in DODPFaultKind.allCases {
      assertThrows(.fault(.getContentList, DODPFault(kind: kind, faultString: "words"))) {
        try response(DODPFixtures.fault(detail: kind.rawValue + "Fault", words: "words"), .getContentList, status: 500)
      }
    }
  }

  func testKADOSNamesItsFaultsAfterTheOperation() {
    assertThrows(.fault(.logOn, DODPFault(kind: .invalidOperation, faultString: nil))) {
      try response(DODPFixtures.fault(detail: "logOn_invalidOperationFault"), .logOn, status: 500)
    }
  }

  func testAFaultWithoutDetailIsPlacedByItsWords() {
    assertThrows(.fault(.issueContent, DODPFault(kind: .noActiveSession, faultString: "No Active Session"))) {
      try response(DODPFixtures.fault(detail: nil, words: "No Active Session"), .issueContent, status: 500)
    }
    assertThrows(.fault(.issueContent, DODPFault(kind: .operationNotSupported, faultString: "operation not-supported"))) {
      try response(DODPFixtures.fault(detail: nil, words: "operation not-supported"), .issueContent, status: 500)
    }
  }

  func testAFaultNothingPlacesStillFails() {
    assertThrows(.fault(.issueContent, DODPFault(kind: nil, faultString: "Something odd"))) {
      try response(DODPFixtures.fault(detail: "weirdFault", words: "Something odd"), .issueContent, status: 500)
    }
  }

  func testAFaultIsAFaultEvenWithAnOKStatus() {
    assertThrows(.fault(.getContentList, DODPFault(kind: .noActiveSession, faultString: nil))) {
      try response(DODPFixtures.fault(detail: "noActiveSessionFault"), .getContentList, status: 200)
    }
  }

  func testAnErrorPageIsItsStatus() {
    assertThrows(.httpStatus(.logOn, 503)) {
      try response(Data("<html><body>Down for maintenance".utf8), .logOn, status: 503)
    }
    assertThrows(.httpStatus(.logOn, 404)) {
      try response(Data("<html><body><p>Not found</p></body></html>".utf8), .logOn, status: 404)
    }
  }

  func testAnAnswerToAnotherOperationFails() {
    XCTAssertThrowsError(try response(DODPFixtures.result(.logOn, "true"), .issueContent)) { error in
      guard case .malformedResponse(.issueContent, _)? = error as? DODPError else {
        return XCTFail("\(error)")
      }
    }
  }

  func testAnAnswerCutShortFails() {
    let whole = DODPFixtures.contentList(ids: ["a", "b", "c"])
    let cut = whole.prefix(whole.count - 60)

    XCTAssertThrowsError(try response(Data(cut), .getContentList)) { error in
      guard case .malformedResponse(.getContentList, _)? = error as? DODPError else {
        return XCTFail("\(error)")
      }
    }
  }

  func testADocumentTypeIsRefusedBeforeReading() {
    let bomb = Data(
      """
      <?xml version="1.0"?><!DOCTYPE lol [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;">]>
      <Envelope><Body><logOnResponse><logOnResult>&b;</logOnResult></logOnResponse></Body></Envelope>
      """.utf8
    )

    XCTAssertThrowsError(try DODPXMLReader.root(of: bomb)) { error in
      XCTAssertEqual(error as? DODPXMLReader.ReadError, .documentTypeDeclaration)
    }
  }

  func testBooleanResultsReadTrueFalseOneAndZeroAndNothingElse() throws {
    for (text, value) in [("true", true), ("1", true), ("false", false), ("0", false)] {
      XCTAssertEqual(try DODPResponseReader.booleanResult(of: try response(DODPFixtures.result(.logOn, text), .logOn), operation: .logOn), value)
    }
    for text in ["", "yes", "TRUE"] {
      XCTAssertThrowsError(try DODPResponseReader.booleanResult(of: try response(DODPFixtures.result(.logOn, text), .logOn), operation: .logOn), text)
    }
    let missing = DODPFixtures.envelope("<ns1:logOnResponse/>")
    XCTAssertThrowsError(try DODPResponseReader.booleanResult(of: try response(missing, .logOn), operation: .logOn))
  }

  // MARK: - Answers

  func testCELAsServiceAttributes() throws {
    let attributes = try DODPServiceAttributes(response: try response(DODPFixtures.celaServiceAttributes, .getServiceAttributes))

    XCTAssertEqual(attributes.serviceProviderID, "org-cnib")
    XCTAssertEqual(attributes.serviceProviderName, "org-cnib")
    XCTAssertNil(attributes.serviceID)
    XCTAssertEqual(attributes.contentSelectionMethods, [.outOfBand])
    XCTAssertFalse(attributes.supportsServerSideBack)
    XCTAssertTrue(attributes.supportsSearch)
    XCTAssertFalse(attributes.supportsAudioLabels)
    XCTAssertEqual(attributes.optionalOperations, [.dynamicMenus])
    XCTAssertTrue(attributes.supports(.dynamicMenus))
    XCTAssertFalse(attributes.supports(.getBookmarks))
  }

  func testServiceAttributesLeftOutReadAsNo() throws {
    let sparse = DODPFixtures.envelope(
      "<ns1:getServiceAttributesResponse><ns1:serviceAttributes><ns1:supportedOptionalOperations>"
        + "<ns1:operation>SOMETHING_NEW</ns1:operation><ns1:operation>GET_BOOKMARKS</ns1:operation>"
        + "</ns1:supportedOptionalOperations></ns1:serviceAttributes></ns1:getServiceAttributesResponse>"
    )
    let attributes = try DODPServiceAttributes(response: try response(sparse, .getServiceAttributes))

    XCTAssertFalse(attributes.supportsSearch)
    XCTAssertEqual(attributes.contentSelectionMethods, [])
    XCTAssertEqual(attributes.optionalOperations, [.getBookmarks])
  }

  func testAContentList() throws {
    let list = try DODPContentList(response: try response(DODPFixtures.contentList(ids: ["a", "", "b"], total: 3, first: 0), .getContentList))

    XCTAssertEqual(list.id, "issued")
    XCTAssertEqual(list.label?.text, "Bookshelf")
    XCTAssertEqual(list.items.map(\.id), ["a", "b"], "an item without an id isn't listed")
    XCTAssertEqual(list.items.first?.label, DODPLabel(text: "Title a", language: "en"))
    XCTAssertEqual(list.items.first?.lastModifiedDate, ISO8601Date.date(from: "2026-11-02T07:00:00Z"))
    XCTAssertEqual(list.totalItems, 3)
    XCTAssertEqual(list.firstItem, 0)
    XCTAssertFalse(list.isEmptyWithTotal)
  }

  func testAListWithOnlyATotal() throws {
    let list = try DODPContentList(response: try response(DODPFixtures.contentList(ids: [], total: 4), .getContentList))

    XCTAssertTrue(list.isEmptyWithTotal)
    XCTAssertTrue(try DODPContentList(response: try response(DODPFixtures.contentList(ids: [], total: 0), .getContentList)).items.isEmpty)
  }

  func testContentMetadata() throws {
    let metadata = try DODPContentMetadata(response: try response(DODPFixtures.contentMetadata, .getContentMetadata), contentID: "asked")

    XCTAssertEqual(metadata.contentID, "cela-1234")
    XCTAssertEqual(metadata.title, "The Hidden Life of Trees")
    XCTAssertEqual(metadata.format, DODPContentFormat.daisy3)
    XCTAssertEqual(metadata.creators, ["Peter Wohlleben", "Jane Billinghurst"])
    XCTAssertEqual(metadata.narrators, ["Mark Bramhall"])
    XCTAssertEqual(metadata.publisher, "CELA")
    XCTAssertEqual(metadata.languages, ["en"])
    XCTAssertEqual(metadata.size, 402_653_184)
    XCTAssertTrue(metadata.requiresReturn)
    XCTAssertEqual(metadata.category, "BOOK")
    XCTAssertEqual(metadata.multimediaType, "audioNCX")
    XCTAssertFalse(metadata.isProtected)
  }

  func testMetadataWithoutTheRequiredReadsSafely() throws {
    let sparse = DODPFixtures.envelope(
      "<ns1:getContentMetadataResponse><ns1:contentMetadata><ns1:metadata>"
        + "<ns1:meta name=\"pdtb2:specVersion\" content=\"2005-1\"/></ns1:metadata></ns1:contentMetadata></ns1:getContentMetadataResponse>"
    )
    let metadata = try DODPContentMetadata(response: try response(sparse, .getContentMetadata), contentID: "asked")

    XCTAssertEqual(metadata.contentID, "asked")
    XCTAssertEqual(metadata.title, "asked")
    XCTAssertTrue(metadata.requiresReturn, "a book that may be a loan keeps Return on offer")
    XCTAssertTrue(metadata.isProtected)
    XCTAssertNil(metadata.size)
  }

  func testResources() throws {
    let data = DODPFixtures.resources([("ncc.html", "application/xhtml+xml", 4176), ("audio/01.mp3", "audio/mpeg", 567_984)])
    let list = try DODPResourceList(response: try response(data, .getContentResources))

    XCTAssertEqual(list.resources.map(\.localURI), ["ncc.html", "audio/01.mp3"])
    XCTAssertEqual(list.resources.map(\.uri), ["https://files.example.org/c/1/ncc.html", "https://files.example.org/c/1/audio/01.mp3"])
    XCTAssertEqual(list.resources.map(\.size), [4176, 567_984])
    XCTAssertEqual(list.totalSize, 572_160)
    XCTAssertEqual(list.returnBy, ISO8601Date.date(from: "2027-01-15T12:00:00Z"))
    XCTAssertFalse(list.isProtected)
  }

  func testAResourceMissingWhatItNeedsFailsTheList() {
    let noSize = DODPFixtures.envelope(
      "<ns1:getContentResourcesResponse><ns1:resources><ns1:resource uri=\"https://x/1.mp3\" mimeType=\"audio/mpeg\" localURI=\"1.mp3\"/></ns1:resources></ns1:getContentResourcesResponse>"
    )

    XCTAssertThrowsError(try DODPResourceList(response: try response(noSize, .getContentResources)))
  }

  func testProtectedResources() throws {
    let data = DODPFixtures.resources([("book.ao", "application/x-pdtb-ao+xml", 10)])

    XCTAssertTrue(try DODPResourceList(response: try response(data, .getContentResources)).isProtected)
  }

  func testQuestionsOfEachKind() throws {
    guard case .questions(let questions) = try DODPQuestions(response: try response(DODPFixtures.searchQuestions, .getQuestions)) else {
      return XCTFail("expected questions")
    }

    XCTAssertEqual(questions.map(\.id), ["q2-1", "q2-3"], "the audio-only question isn't offered")
    XCTAssertEqual(questions[0].kind, .input(types: [.textAlphanumeric]))
    XCTAssertEqual(questions[0].label?.text, "Full text search")
    guard case .multipleChoice(let choices, let allowsMultiple) = questions[1].kind else {
      return XCTFail("expected choices")
    }
    XCTAssertTrue(allowsMultiple)
    XCTAssertEqual(choices.map(\.id), ["c1", "c2"])
    XCTAssertEqual(choices[1].label, DODPLabel(text: "DAISY 3", language: "fr"))
  }

  func testCELAsMainMenuIsOneChoiceOfTwo() throws {
    guard case .questions(let questions) = try DODPQuestions(response: try response(DODPFixtures.celaMainMenu, .getQuestions)) else {
      return XCTFail("expected questions")
    }

    XCTAssertEqual(questions.map(\.id), ["q1"])
    XCTAssertEqual(questions[0].label?.text, "Search or browse")
    guard case .multipleChoice(let choices, let allowsMultiple) = questions[0].kind else {
      return XCTFail("expected choices")
    }
    XCTAssertFalse(allowsMultiple)
    XCTAssertEqual(choices.map(\.id), ["c1", "c3"])
    XCTAssertEqual(choices.map { $0.label?.text }, ["Keyword search", "Browse by category"])
  }

  func testQuestionsEndingInAListOrWords() throws {
    XCTAssertEqual(try DODPQuestions(response: try response(DODPFixtures.questionsLeadingToList, .getQuestions)), .contentList(id: "search-42"))
    XCTAssertEqual(
      try DODPQuestions(response: try response(DODPFixtures.questionsEndingWithWords, .getQuestions)),
      .message(DODPLabel(text: "Your book has been added.", language: "en"))
    )
  }

  func testQuestionsWithNothingToAskFail() {
    let empty = DODPFixtures.envelope("<ns1:getQuestionsResponse><ns1:questions/></ns1:getQuestionsResponse>")

    XCTAssertThrowsError(try DODPQuestions(response: try response(empty, .getQuestions)))
  }
}
