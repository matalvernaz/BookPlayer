//
//  DODPFixtures.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

@testable import BookPlayer

/// DAISY Online answers for tests (fork), in the shapes real services send: KADOS's prefixes (ns1 for
/// DAISY Online, ns2 for Dublin Core in metadata). CELA's own answers are in `DODPCELAFixtures.swift`.
enum DODPFixtures {
  static let serviceURL = URL(string: "https://dodp.example.org/service")!

  /// Who the tests say is reading
  static let readingSystem = DODPReadingSystemAttributes.bookPlayer(version: "6.1", language: "en-CA")

  /// A client of the fake library, signed in as "reader"; a test that paces retries passes its own sleep
  static func client(
    transport: DODPTransport,
    username: String = "reader",
    url: URL = serviceURL,
    sleep: @escaping DODPPause = DODPPauses.real
  ) throws -> DODPClient {
    try DODPClient(
      account: .init(serviceURL: url, username: username, password: "secret"),
      readingSystem: readingSystem,
      transport: transport,
      sleep: sleep
    )
  }

  /// `body` inside a SOAP envelope as KADOS writes one
  static func envelope(_ body: String) -> Data {
    Data(
      """
      <?xml version="1.0" encoding="UTF-8"?>
      <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" \
      xmlns:ns1="http://www.daisy.org/ns/daisy-online/" xmlns:ns2="http://purl.org/dc/elements/1.1/">\
      <SOAP-ENV:Body>\(body)</SOAP-ENV:Body></SOAP-ENV:Envelope>
      """.utf8
    )
  }

  static func result(_ operation: DODPOperation, _ value: String) -> Data {
    envelope("<ns1:\(operation.responseElement)><ns1:\(operation.resultElement)>\(value)</ns1:\(operation.resultElement)></ns1:\(operation.responseElement)>")
  }

  /// A SOAP fault as KADOS sends one: faultcode, words, and the fault's element in the detail
  static func fault(detail: String?, words: String? = nil) -> Data {
    let detailElement = detail.map { "<detail><ns1:\($0)/></detail>" } ?? ""
    let wordsElement = words.map { "<faultstring>\($0)</faultstring>" } ?? ""
    return envelope("<SOAP-ENV:Fault><faultcode>SOAP-ENV:Client</faultcode>\(wordsElement)<faultactor></faultactor>\(detailElement)</SOAP-ENV:Fault>")
  }

  /// A content list holding `ids` as items, titled "Title <id>", claiming `total` items in all
  static func contentList(_ id: String = "issued", ids: [String], total: Int? = nil, first: Int? = nil) -> Data {
    let items = ids.map {
      "<ns1:contentItem id=\"\($0)\" lastModifiedDate=\"2026-11-02T10:00:00+03:00\"><ns1:label xml:lang=\"en\"><ns1:text>Title \($0)</ns1:text></ns1:label></ns1:contentItem>"
    }.joined()
    let range = first.map { " firstItem=\"\($0)\" lastItem=\"\($0 + ids.count - 1)\"" } ?? ""
    return envelope(
      """
      <ns1:getContentListResponse><ns1:contentList totalItems="\(total ?? ids.count)"\(range) id="\(id)">\
      <ns1:label xml:lang="en"><ns1:text>Bookshelf</ns1:text></ns1:label>\(items)</ns1:contentList></ns1:getContentListResponse>
      """
    )
  }

  static let contentMetadata = envelope(
    """
    <ns1:getContentMetadataResponse><ns1:contentMetadata requiresReturn="true" category="BOOK"><ns1:metadata>\
    <ns2:title>The Hidden Life of Trees</ns2:title><ns2:identifier>cela-1234</ns2:identifier>\
    <ns2:publisher>CELA</ns2:publisher><ns2:format>ANSI/NISO Z39.86-2005</ns2:format>\
    <ns2:language>en</ns2:language><ns2:description>Trees talk.</ns2:description>\
    <ns2:creator>Peter Wohlleben</ns2:creator><ns2:creator>Jane Billinghurst</ns2:creator>\
    <ns1:narrator>Mark Bramhall</ns1:narrator><ns1:size>402653184</ns1:size>\
    <ns1:meta name="dtb:multimediaType" content="audioNCX"/></ns1:metadata></ns1:contentMetadata></ns1:getContentMetadataResponse>
    """
  )

  static func resources(_ entries: [(localURI: String, mimeType: String, size: Int)], returnBy: String? = "2027-01-15T12:00:00Z") -> Data {
    let items = entries.map {
      "<ns1:resource uri=\"https://files.example.org/c/1/\($0.localURI)\" mimeType=\"\($0.mimeType)\" size=\"\($0.size)\" localURI=\"\($0.localURI)\" lastModifiedDate=\"2011-07-18T14:20:58+03:00\"/>"
    }.joined()
    let returnByAttribute = returnBy.map { " returnBy=\"\($0)\"" } ?? ""
    return envelope("<ns1:getContentResourcesResponse><ns1:resources\(returnByAttribute)>\(items)</ns1:resources></ns1:getContentResourcesResponse>")
  }

  /// The search menu as Kolibre's recorded test service asks it: a text field, an audio field, and a
  /// choice of formats that allows several
  static let searchQuestions = envelope(
    """
    <ns1:getQuestionsResponse><ns1:questions>\
    <ns1:inputQuestion id="q2-1"><ns1:inputTypes><ns1:input type="TEXT_ALPHANUMERIC"/></ns1:inputTypes>\
    <ns1:label xml:lang="en"><ns1:text>Full text search</ns1:text></ns1:label></ns1:inputQuestion>\
    <ns1:inputQuestion id="q2-2"><ns1:inputTypes><ns1:input type="AUDIO"/></ns1:inputTypes>\
    <ns1:label xml:lang="en"><ns1:text>Full audio search</ns1:text></ns1:label></ns1:inputQuestion>\
    <ns1:multipleChoiceQuestion id="q2-3" allowMultipleSelections="true">\
    <ns1:label xml:lang="en"><ns1:text>Categories</ns1:text></ns1:label><ns1:choices>\
    <ns1:choice id="c1"><ns1:label xml:lang="en"><ns1:text>Daisy 2.02</ns1:text></ns1:label></ns1:choice>\
    <ns1:choice id="c2"><ns1:label xml:lang="fr"><ns1:text>DAISY 3</ns1:text></ns1:label></ns1:choice>\
    </ns1:choices></ns1:multipleChoiceQuestion></ns1:questions></ns1:getQuestionsResponse>
    """
  )

  static let questionsLeadingToList = envelope(
    "<ns1:getQuestionsResponse><ns1:questions><ns1:contentListRef>search-42</ns1:contentListRef></ns1:questions></ns1:getQuestionsResponse>"
  )

  static let questionsEndingWithWords = envelope(
    "<ns1:getQuestionsResponse><ns1:questions><ns1:label xml:lang=\"en\"><ns1:text>Your book has been added.</ns1:text></ns1:label></ns1:questions></ns1:getQuestionsResponse>"
  )
}
