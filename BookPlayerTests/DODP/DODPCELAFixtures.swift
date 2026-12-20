//
//  DODPCELAFixtures.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// CELA's own answers (fork), captured from https://dodp.celalibrary.ca/ on 2026-12-19 with a test
/// account. Byte for byte unless a comment says otherwise. The test account's name never appears in them.
extension DODPFixtures {
  /// CELA's answer to getServiceAttributes, asked without signing in on 2026-12-19, byte for byte
  static let celaServiceAttributes = Data(
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:getServiceAttributesResponse><ns1:serviceAttributes><ns1:serviceProvider id="org-cnib"><ns1:label xml:lang="en" dir="ltr"><ns1:text>org-cnib</ns1:text></ns1:label></ns1:serviceProvider><ns1:service/><ns1:supportedContentSelectionMethods><ns1:method>OUT_OF_BAND</ns1:method></ns1:supportedContentSelectionMethods><ns1:supportsServerSideBack>false</ns1:supportsServerSideBack><ns1:supportsSearch>true</ns1:supportsSearch><ns1:supportedUplinkAudioCodecs/><ns1:supportsAudioLabels>false</ns1:supportsAudioLabels><ns1:supportedOptionalOperations><ns1:operation>DYNAMIC_MENUS</ns1:operation></ns1:supportedOptionalOperations></ns1:serviceAttributes></ns1:getServiceAttributesResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>

    """.utf8
  )


  /// CELA's answer to getContentList("issued", 0, -1) for an account with nothing borrowed, signed in on
  /// 2026-12-19, byte for byte: no items, and lastItem -1
  static let celaEmptyBookshelf = Data(
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:getContentListResponse><ns1:contentList totalItems="0" firstItem="0" lastItem="-1" id="issued"><ns1:label xml:lang="en" dir="ltr"><ns1:text>issued</ns1:text></ns1:label></ns1:contentList></ns1:getContentListResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>

    """.utf8
  )


  /// CELA's answer to logOff on 2026-12-19, byte for byte: false, though the session it ended was fine
  static let celaLogOff = Data(
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:logOffResponse><ns1:logOffResult>false</ns1:logOffResult></ns1:logOffResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>

    """.utf8
  )


  /// CELA's main menu, getQuestions answering "default", signed in on 2026-12-19, byte for byte
  static let celaMainMenu = Data(
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:getQuestionsResponse><ns1:questions><ns1:multipleChoiceQuestion id="q1" allowMultipleSelections="false"><ns1:label xml:lang="en" dir="ltr"><ns1:text>Search or browse</ns1:text></ns1:label><ns1:choices><ns1:choice id="c1"><ns1:label xml:lang="en" dir="ltr"><ns1:text>Keyword search</ns1:text></ns1:label></ns1:choice><ns1:choice id="c3"><ns1:label xml:lang="en" dir="ltr"><ns1:text>Browse by category</ns1:text></ns1:label></ns1:choice></ns1:choices></ns1:multipleChoiceQuestion></ns1:questions></ns1:getQuestionsResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>

    """.utf8
  )

  /// CELA's bookshelf (getContentList "issued") with one book on it, 2026-12-19, byte for byte. It came
  /// to "new" first and moved here once issueContent was called for it
  static let celaBookshelfBook = Data(
    #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:getContentListResponse><ns1:contentList totalItems="1" firstItem="0" lastItem="-1" id="issued"><ns1:label xml:lang="en" dir="ltr"><ns1:text>issued</ns1:text></ns1:label><ns1:contentItem id="120086"><ns1:label xml:lang="en" dir="ltr"><ns1:text>Aliens Stole My Body</ns1:text></ns1:label></ns1:contentItem></ns1:contentList></ns1:getContentListResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>
    """#.utf8
  )

  /// getContentMetadata for that book, byte for byte: an empty narrator, and requiresReturn true (CELA
  /// said it of all six books asked about)
  static let celaBookMetadata = Data(
    #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/" xmlns:ns2="http://purl.org/dc/elements/1.1/"><SOAP-ENV:Body><ns1:getContentMetadataResponse><ns1:contentMetadata category="" requiresReturn="true"><ns1:sample/><ns1:metadata><ns2:title>Aliens Stole My Body</ns2:title><ns2:identifier>120086</ns2:identifier><ns2:format>ANSI/NISO Z39.86-2005</ns2:format><ns2:rights>Bruce Coville</ns2:rights><ns2:description>An alien villain has stolen Rod Allbright's body. Now Rod must try to get back his body without giving up his brain -- and its secrets.</ns2:description><ns2:creator>Bruce Coville</ns2:creator><ns1:narrator></ns1:narrator><ns1:size>98280845</ns1:size></ns1:metadata></ns1:contentMetadata></ns1:getContentMetadataResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>
    """#.utf8
  )

  /// issueContent for a search result, byte for byte: CELA took the borrow, but answers with an
  /// invalidParameter fault whose words say so. The book came in its "new" list minutes later
  static let celaBorrowBeingProcessed = Data(
    #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><SOAP-ENV:Fault><faultcode>SOAP-ENV:Client</faultcode><faultstring>The title is being processed and will be available in your bookshelf shortly. Please check your bookshelf in few minutes.</faultstring><faultactor></faultactor><detail><ns1:invalidParameterFault/></detail></SOAP-ENV:Fault></SOAP-ENV:Body></SOAP-ENV:Envelope>
    """#.utf8
  )

  /// issueContent for the book once it was in the "new" list, byte for byte: true
  static let celaIssued = Data(
    #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:issueContentResponse><ns1:issueContentResult>true</ns1:issueContentResult></ns1:issueContentResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>
    """#.utf8
  )

  /// CELA's answer to choosing "Keyword search" (q1 = c1) in its main menu, byte for byte: one text field
  static let celaKeywordQuestion = Data(
    #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:getQuestionsResponse><ns1:questions><ns1:inputQuestion id="q1-c1"><ns1:inputTypes><ns1:input type="TEXT_ALPHANUMERIC"/></ns1:inputTypes><ns1:label xml:lang="en" dir="ltr"><ns1:text>Search by title or author</ns1:text></ns1:label></ns1:inputQuestion></ns1:questions></ns1:getQuestionsResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>
    """#.utf8
  )

  /// CELA's answer to the keyword field (q1-c1 = "aliens stole my body"), byte for byte: a list to fetch
  static let celaSearchAnswer = Data(
    #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:getQuestionsResponse><ns1:questions><ns1:contentListRef>q1-c1-aliens stole my body</ns1:contentListRef></ns1:questions></ns1:getQuestionsResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>
    """#.utf8
  )

  /// That list, byte for byte: seven editions, DAISY 2.02 and 3, audio and text
  static let celaSearchResults = Data(
    #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:getContentListResponse><ns1:contentList totalItems="7" firstItem="0" lastItem="-1" id="q1-c1-aliens stole my body"><ns1:label xml:lang="en" dir="ltr"><ns1:text>q1-c1-aliens stole my body</ns1:text></ns1:label><ns1:contentItem id="120086-searchRef-D3_AUD_D2P" lastModifiedDate="2021-08-18"><ns1:label xml:lang="English" dir="ltr"><ns1:text>Aliens Stole My Body</ns1:text></ns1:label></ns1:contentItem><ns1:contentItem id="120086-searchRef-D3_TXT_D2P" lastModifiedDate="2021-08-18"><ns1:label xml:lang="English" dir="ltr"><ns1:text>Aliens Stole My Body</ns1:text></ns1:label></ns1:contentItem><ns1:contentItem id="766399-searchRef-D3_AUD_D2P" lastModifiedDate="2019-12-27"><ns1:label xml:lang="English" dir="ltr"><ns1:text>Aliens Stole My Body</ns1:text></ns1:label></ns1:contentItem><ns1:contentItem id="766399-searchRef-D3_TXT_D2P" lastModifiedDate="2019-12-27"><ns1:label xml:lang="English" dir="ltr"><ns1:text>Aliens Stole My Body</ns1:text></ns1:label></ns1:contentItem><ns1:contentItem id="4847058-searchRef-D2_AUD_D2P" lastModifiedDate="2022-09-03"><ns1:label xml:lang="English" dir="ltr"><ns1:text>Aliens stole my body (A Minstrel Paperback original #Vol. 4)</ns1:text></ns1:label></ns1:contentItem><ns1:contentItem id="6268552-searchRef-D3_AUD_D2P" lastModifiedDate="2024-11-08"><ns1:label xml:lang="English" dir="ltr"><ns1:text>Aliens Ate My Homework: Aliens Ate My Homework; I Left My Sneakers In Dimension X; The Search For Snout; Aliens Stole My Body (Rod Allbright and the Galactic Patrol)</ns1:text></ns1:label></ns1:contentItem><ns1:contentItem id="6268552-searchRef-D3_TXT_D2P" lastModifiedDate="2024-11-08"><ns1:label xml:lang="English" dir="ltr"><ns1:text>Aliens Ate My Homework: Aliens Ate My Homework; I Left My Sneakers In Dimension X; The Search For Snout; Aliens Stole My Body (Rod Allbright and the Galactic Patrol)</ns1:text></ns1:label></ns1:contentItem></ns1:contentList></ns1:getContentListResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>
    """#.utf8
  )

  /// getContentResources for the book, trimmed to three of its 40 resources (the package file, a SMIL
  /// file, an audio file). Every file is on Amazon S3, not CELA's own host, with flat names
  static let celaResources = Data(
    #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ns1="http://www.daisy.org/ns/daisy-online/"><SOAP-ENV:Body><ns1:getContentResourcesResponse><ns1:resources lastModifiedDate="2026-12-19T17:48:48-05:00"><ns1:resource uri="https://cnib-test-dodp-storage.s3.ca-central-1.amazonaws.com/new/TITLE/6997573_120086_8082_D3_AUD_D2P/Aliens_Stole_My_Body00001.smil" mimeType="application/smil" size="19165" localURI="Aliens_Stole_My_Body00001.smil" lastModifiedDate="2026-12-19T22:46:31+00:00"/><ns1:resource uri="https://cnib-test-dodp-storage.s3.ca-central-1.amazonaws.com/new/TITLE/6997573_120086_8082_D3_AUD_D2P/Aliens_Stole_My_Body_001.mp3" mimeType="audio/mpeg" size="2776695" localURI="Aliens_Stole_My_Body_001.mp3" lastModifiedDate="2026-12-19T22:46:31+00:00"/><ns1:resource uri="https://cnib-test-dodp-storage.s3.ca-central-1.amazonaws.com/new/TITLE/6997573_120086_8082_D3_AUD_D2P/Aliens_Stole_My_Body.opf" mimeType="text/xml" size="4616" localURI="Aliens_Stole_My_Body.opf" lastModifiedDate="2026-12-19T22:46:31+00:00"/></ns1:resources></ns1:getContentResourcesResponse></SOAP-ENV:Body></SOAP-ENV:Envelope>
    """#.utf8
  )
}
