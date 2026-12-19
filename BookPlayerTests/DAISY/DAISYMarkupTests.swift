//
//  DAISYMarkupTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// The forgiving markup reader against the things real ncc.html and SMIL files do (fork)
final class DAISYMarkupTests: XCTestCase {
  func testUppercaseTagsAndUnquotedAttributes() {
    let document = DAISYMarkup.parse("<HTML><BODY><H1 CLASS=title ID=h1_1><A HREF=a.smil#p1>Title</A></H1></BODY></HTML>")
    let heading = document.firstElement(named: "h1")
    XCTAssertEqual(heading?.attribute("class"), "title")
    XCTAssertEqual(heading?.id, "h1_1")
    XCTAssertEqual(heading?.firstDescendant(named: "a")?.attribute("href"), "a.smil#p1")
    XCTAssertEqual(heading?.text, "Title")
  }

  func testValuelessAndSingleQuotedAttributes() {
    let document = DAISYMarkup.parse("<input disabled type='text' value=\"a 'b'\">")
    let input = document.firstElement(named: "input")
    XCTAssertEqual(input?.attribute("disabled"), "")
    XCTAssertEqual(input?.attribute("type"), "text")
    XCTAssertEqual(input?.attribute("value"), "a 'b'")
  }

  func testAttributeLookupIgnoresCaseAndPrefix() {
    let document = DAISYMarkup.parse("<audio src=\"a.mp3\" clipBegin=\"0:00:01\" smil:clipEnd=\"0:00:02\"/>")
    let audio = document.firstElement(named: "audio")
    XCTAssertEqual(audio?.attribute("clip-begin", "clipbegin"), "0:00:01")
    XCTAssertEqual(audio?.attribute("clipEnd"), "0:00:02")
  }

  func testDoctypeWithAnInternalSubset() {
    let text = """
      <?xml version="1.0"?>
      <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0//EN" "x.dtd" [
        <!ENTITY custom "a > b">
        <!ATTLIST h1 class CDATA #IMPLIED>
      ]>
      <html><body><h1 id="first">One</h1></body></html>
      """
    let document = DAISYMarkup.parse(text)
    XCTAssertEqual(document.documentElement?.localName, "html")
    XCTAssertEqual(document.element(withID: "first")?.text, "One")
    // The ">" of the ATTLIST inside the brackets doesn't end the DOCTYPE, so no "]>" is left as text
    XCTAssertEqual(document.root.text, "One")
  }

  func testCommentsProcessingInstructionsAndCDATA() {
    let text = "<smil><!-- <par id=\"hidden\"/> --><?pi stuff?><body><![CDATA[a < b & c]]><par id=\"seen\"/></body></smil>"
    let document = DAISYMarkup.parse(text)
    XCTAssertNil(document.element(withID: "hidden"))
    XCTAssertNotNil(document.element(withID: "seen"))
    XCTAssertEqual(document.firstElement(named: "body")?.text, "a < b & c")
  }

  func testEntities() {
    let document = DAISYMarkup.parse("<h1 title=\"Tom &amp; Jerry\">Galdh&oslash;piggen &#8212; &#x201C;peak&#x201D; &#150; &AMP; &unknown; & alone &nbsp;end</h1>")
    let heading = document.firstElement(named: "h1")
    XCTAssertEqual(heading?.attribute("title"), "Tom & Jerry")
    // &#150; is windows-1252's en dash, as browsers read it; an unknown name and a lone & stay as written
    XCTAssertEqual(heading?.text, "Galdhøpiggen — “peak” – & &unknown; & alone end")
  }

  func testVoidElementsDontSwallowWhatFollows() {
    let document = DAISYMarkup.parse("<html><head><meta name=\"dc:title\" content=\"Book\"><meta name=\"ncc:totalTime\" content=\"1:00:00\"></head><body><h1 id=\"a\">A</h1></body></html>")
    let metas = document.descendants(named: "meta")
    XCTAssertEqual(metas.count, 2)
    XCTAssertTrue(metas.allSatisfy { $0.elementChildren.isEmpty })
    // The heading lands in the body, not inside a meta
    XCTAssertEqual(document.element(withID: "a")?.ancestorOrSelf(named: "body")?.localName, "body")
  }

  func testUnquotedValueRightAgainstSelfClosingSlash() {
    let document = DAISYMarkup.parse("<head><meta name=dc:title content=Book/><h1 id=after>After</h1></head>")
    XCTAssertEqual(document.firstElement(named: "meta")?.attribute("content"), "Book")
    XCTAssertEqual(document.element(withID: "after")?.parent?.localName, "head")
  }

  func testMismatchedEndTags() {
    // </b> closes the <i> left open inside it; the stray </span> is ignored
    let document = DAISYMarkup.parse("<body><b>bold <i>both</b> plain</span><h1 id=\"x\">X</h1></body>")
    let bold = document.firstElement(named: "b")
    XCTAssertEqual(bold?.text, "bold both")
    XCTAssertEqual(document.element(withID: "x")?.parent?.localName, "body")
  }

  func testUnclosedElementsAtTheEnd() {
    let document = DAISYMarkup.parse("<smil><body><par id=\"p1\"><audio src=\"a.mp3\">")
    XCTAssertEqual(document.element(withID: "p1")?.firstDescendant(named: "audio")?.attribute("src"), "a.mp3")
  }

  func testUnterminatedComment() {
    let document = DAISYMarkup.parse("<body><h1 id=\"a\">A</h1><!-- never closed <h1 id=\"b\">B</h1>")
    XCTAssertNotNil(document.element(withID: "a"))
    XCTAssertNil(document.element(withID: "b"))
  }

  func testUnclosedQuoteStopsAtTheEndOfTheTag() {
    let document = DAISYMarkup.parse("<body><a href=\"a.smil#x>Link</a><h1 id=\"next\">N</h1></body>")
    XCTAssertEqual(document.firstElement(named: "a")?.attribute("href"), "a.smil#x")
    XCTAssertNotNil(document.element(withID: "next"))
  }

  func testLiteralLessThanIsText() {
    let document = DAISYMarkup.parse("<p>1 < 2 and </ > too</p>")
    XCTAssertEqual(document.firstElement(named: "p")?.text, "1 < 2 and </ > too")
  }

  func testScriptAndStyleContentIsSkipped() {
    let document = DAISYMarkup.parse("<html><head><style>h1 > a { }</style><script>if (a < b) { x = '</div>'; }</script></head><body><h1 id=\"h\">H</h1></body></html>")
    XCTAssertEqual(document.element(withID: "h")?.text, "H")
    XCTAssertEqual(document.descendants(named: "h1").count, 1)
    XCTAssertEqual(document.firstElement(named: "script")?.elementChildren.count, 0)
  }

  func testNamespacePrefixesAndDocumentOrder() {
    let text = """
      <package xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata><dc-metadata>
      <dc:Title>ARE YOU READY?</dc:Title><dc:Identifier id="uid">X-1</dc:Identifier>
      </dc-metadata></metadata></package>
      """
    let document = DAISYMarkup.parse(text)
    XCTAssertEqual(document.firstElement(named: "title")?.text, "ARE YOU READY?")
    XCTAssertEqual(document.firstElement(named: "title")?.name, "dc:title")
    XCTAssertEqual(document.allElements.map(\.localName), ["package", "metadata", "dc-metadata", "title", "identifier"])
  }

  func testTextCollapsesWhitespaceAndBreaks() {
    let document = DAISYMarkup.parse("<text>A SHORT MANUAL\n   ON\tDISASTER<br>PREPAREDNESS\n</text>")
    XCTAssertEqual(document.firstElement(named: "text")?.text, "A SHORT MANUAL ON DISASTER PREPAREDNESS")
  }

  func testIDLookupExactFirstThenIgnoringCase() {
    let document = DAISYMarkup.parse("<body><p id=\"Par_1\">upper</p><p id=\"par_1\">lower</p><p id=\"Only_Upper\">u</p></body>")
    XCTAssertEqual(document.element(withID: "par_1")?.text, "lower")
    XCTAssertEqual(document.element(withID: "Par_1")?.text, "upper")
    XCTAssertEqual(document.element(withID: "only_upper")?.text, "u")
    XCTAssertNil(document.element(withID: "missing"))
  }

  func testDuplicateAttributesFirstWins() {
    let document = DAISYMarkup.parse("<a href=\"first\" HREF=\"second\">x</a>")
    XCTAssertEqual(document.firstElement(named: "a")?.attribute("href"), "first")
  }

  func testGarbageDoesNotCrash() {
    let inputs = ["", "<", "<<<>>>", "</", "<!", "<!--", "<![CDATA[", "<?", "<a", "<a b", "<a b=", "<a b=\"", "&", "&#", "&#x;", "&#99999999999;", "<a/b/c>", "\u{0}<\u{0}>"]
    for input in inputs {
      _ = DAISYMarkup.parse(input)
    }
    // Reached without crashing or hanging
    XCTAssertTrue(true)
  }

  func testNonASCIIText() {
    let document = DAISYMarkup.parse("<h1 id=\"日本\">日本語の本 — Ελληνικά</h1>")
    XCTAssertEqual(document.element(withID: "日本")?.text, "日本語の本 — Ελληνικά")
  }
}
