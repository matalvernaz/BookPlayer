//
//  DODPEnvelopeTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// The requests as a service reads them (fork): every element in the DAISY Online namespace, parameters
/// in the schema's order, every value escaped. Each request is read back with the strict reader.
final class DODPEnvelopeTests: XCTestCase {
  private func operationElement(_ request: DODPRequest, file: StaticString = #filePath, line: UInt = #line) throws -> DODPXMLElement {
    let root = try DODPXMLReader.root(of: DODPEnvelope.data(for: request))
    XCTAssertEqual(root.localName, "Envelope", file: file, line: line)
    XCTAssertEqual(root.namespaceURI, DODPNamespace.soapEnvelope, file: file, line: line)
    let body = try XCTUnwrap(root.child("Body"), file: file, line: line)
    let element = try XCTUnwrap(body.children.first, file: file, line: line)
    XCTAssertEqual(element.localName, request.operation.rawValue, file: file, line: line)
    assertAllInDODPNamespace(element, file: file, line: line)
    return element
  }

  private func assertAllInDODPNamespace(_ element: DODPXMLElement, file: StaticString, line: UInt) {
    XCTAssertEqual(element.namespaceURI, DODPNamespace.daisyOnline, "\(element.localName)", file: file, line: line)
    for child in element.children {
      assertAllInDODPNamespace(child, file: file, line: line)
    }
  }

  func testLogOnCarriesTheNameAndPasswordEscaped() throws {
    let element = try operationElement(.logOn(username: "reader&co", password: "p<a>ss\"'word"))

    XCTAssertEqual(element.children.map(\.localName), ["username", "password"])
    XCTAssertEqual(element.childText("username"), "reader&co")
    XCTAssertEqual(element.childText("password"), "p<a>ss\"'word")
  }

  func testCharactersXMLCantCarryAreLeftOut() throws {
    let element = try operationElement(.getQuestions([DODPUserResponse(questionID: "q1", value: "tree\u{0}s\u{1B} é 🌲")]))

    XCTAssertEqual(element.child("userResponses")?.child("userResponse")?.attributes["value"], "trees é 🌲")
  }

  func testContentListAsksByIdAndRange() throws {
    let element = try operationElement(.wholeContentList(DODPContentListID.issued))

    XCTAssertEqual(element.children.map(\.localName), ["id", "firstItem", "lastItem"])
    XCTAssertEqual(element.children.map(\.trimmedText), ["issued", "0", "-1"])
  }

  func testBookOperationsCarryTheContentID() throws {
    let requests: [DODPRequest] = [
      .getContentMetadata(contentID: "c1"), .getContentResources(contentID: "c1"),
      .issueContent(contentID: "c1"), .returnContent(contentID: "c1"),
    ]
    for request in requests {
      let element = try operationElement(request)
      XCTAssertEqual(element.children.map(\.localName), ["contentID"], "\(request)")
      XCTAssertEqual(element.childText("contentID"), "c1", "\(request)")
    }
  }

  func testOperationsWithoutParametersAreEmpty() throws {
    for request in [DODPRequest.logOff, .getServiceAttributes] {
      XCTAssertTrue(try operationElement(request).children.isEmpty, "\(request)")
    }
  }

  func testQuestionAnswersCarryIdsAndValuesAndTheReservedOnesNoValue() throws {
    let element = try operationElement(.getQuestions([
      .mainMenu,
      DODPUserResponse(questionID: "q2-3", value: "c1"),
      DODPUserResponse(questionID: "q2-3", value: "c2"),
    ]))

    let responses = try XCTUnwrap(element.child("userResponses")).children("userResponse")
    XCTAssertEqual(responses.map { $0.attributes["questionID"] }, ["default", "q2-3", "q2-3"])
    XCTAssertEqual(responses.map { $0.attributes["value"] }, [nil, "c1", "c2"])
  }

  func testReadingSystemAttributesFollowTheSchemasOrder() throws {
    let attributes = DODPReadingSystemAttributes.bookPlayer(version: "6.1", language: "fr-CA")
    let element = try operationElement(.setReadingSystemAttributes(attributes))

    let system = try XCTUnwrap(element.child("readingSystemAttributes"))
    XCTAssertEqual(system.children.map(\.localName), ["manufacturer", "model", "version", "config"])
    XCTAssertEqual(system.childText("version"), "6.1")
    let config = try XCTUnwrap(system.child("config"))
    XCTAssertEqual(config.children.map(\.localName), [
      "supportsMultipleSelections", "preferredUILanguage", "supportedContentFormats",
      "supportedContentProtectionFormats", "supportedMimeTypes", "supportedInputTypes", "requiresAudioLabels",
    ])
    XCTAssertEqual(config.childText("supportsMultipleSelections"), "false")
    XCTAssertEqual(config.childText("preferredUILanguage"), "fr-CA")
    XCTAssertEqual(config.child("supportedContentFormats")?.children.map(\.trimmedText), ["Daisy 2.02", "ANSI/NISO Z39.86-2005"])
    XCTAssertEqual(config.child("supportedContentProtectionFormats")?.children.count, 0)
    XCTAssertEqual(config.child("supportedMimeTypes")?.children.map { $0.attributes["type"] }, ["audio/mpeg", "audio/mp4", "audio/x-wav"])
    XCTAssertEqual(config.child("supportedInputTypes")?.children.map { $0.attributes["type"] }, ["TEXT_ALPHANUMERIC", "TEXT_NUMERIC"])
    XCTAssertEqual(config.childText("requiresAudioLabels"), "false")
    XCTAssertNil(system.child("serialNumber"))
  }

  func testTheLanguageFallsBackWhenTheDeviceNamesNone() {
    XCTAssertEqual(DODPReadingSystemAttributes.current(preferredLanguages: []).preferredUILanguage, "en")
    XCTAssertEqual(DODPReadingSystemAttributes.current(preferredLanguages: ["de-CH", "en"]).preferredUILanguage, "de-CH")
  }

  func testSOAPActionsAreQuotedSlashNames() {
    XCTAssertEqual(DODPOperation.logOn.soapAction, "\"/logOn\"")
    XCTAssertEqual(DODPOperation.getContentResources.soapAction, "\"/getContentResources\"")
  }

  /// Nor which book or list a request is about: that says what the reader borrows and looks for
  func testTheLogNeverHoldsThePasswordASearchOrABook() {
    let logOn = DODPRequest.logOn(username: "reader", password: "secret")
    let search = DODPRequest.getQuestions([DODPUserResponse(questionID: "q", value: "my private search")])
    let aboutABook: [DODPRequest] = [
      .getContentMetadata(contentID: "book-c9"),
      .getContentResources(contentID: "book-c9"),
      .issueContent(contentID: "book-c9"),
      .returnContent(contentID: "book-c9"),
    ]

    XCTAssertFalse("\(logOn)".contains("secret"))
    XCTAssertFalse(String(reflecting: logOn).contains("secret"))
    XCTAssertFalse("\(search)".contains("private"))
    XCTAssertEqual(aboutABook.map { "\($0)" }, aboutABook.map(\.operation.rawValue))
    XCTAssertEqual("\(DODPRequest.getContentList(id: "search-list", firstItem: 0, lastItem: 9))", "getContentList(0...9)")
  }
}
