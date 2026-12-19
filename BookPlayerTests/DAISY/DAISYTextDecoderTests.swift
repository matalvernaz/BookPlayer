//
//  DAISYTextDecoderTests.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import XCTest

@testable import BookPlayer

/// Character sets as real DAISY books get them wrong (fork)
final class DAISYTextDecoderTests: XCTestCase {
  /// "Galdhøpiggen" with quotes either side, as the Mountains sample's master.smil has it in windows-1252
  private let galdhopiggen1252: [UInt8] = [0x93] + Array("Galdh".utf8) + [0xF8] + Array("piggen".utf8) + [0x94]
  private let galdhopiggenText = "\u{201C}Galdh\u{00F8}piggen\u{201D}"

  func testDeclaredWindows1252InTheXMLDeclaration() {
    let bytes = Array("<?xml version=\"1.0\" encoding=\"windows-1252\"?><ref title=\"".utf8) + galdhopiggen1252 + Array("\"/>".utf8)
    let text = DAISYTextDecoder.decode(Data(bytes))
    XCTAssertTrue(text.contains(galdhopiggenText), text)
  }

  func testUndeclaredWindows1252FallsBackFromInvalidUTF8() {
    let bytes = Array("<html><h1>".utf8) + galdhopiggen1252 + Array("</h1></html>".utf8)
    XCTAssertTrue(DAISYTextDecoder.decode(Data(bytes)).contains(galdhopiggenText))
  }

  func testDeclaredUTF8ThatIsReallyWindows1252() {
    let bytes = Array("<?xml version=\"1.0\" encoding=\"utf-8\"?><h1>".utf8) + galdhopiggen1252 + Array("</h1>".utf8)
    XCTAssertTrue(DAISYTextDecoder.decode(Data(bytes)).contains(galdhopiggenText))
  }

  func testISO88591IsReadAsWindows1252() {
    // 0x93 and 0x94 are control characters in ISO-8859-1 but quotes in 1252, which is what the book meant
    let bytes = Array("<?xml version='1.0' encoding='ISO-8859-1'?><h1>".utf8) + galdhopiggen1252 + Array("</h1>".utf8)
    XCTAssertTrue(DAISYTextDecoder.decode(Data(bytes)).contains(galdhopiggenText))
  }

  func testMetaCharsetInHTML() {
    let head = "<html><head><meta http-equiv=\"Content-type\" content=\"text/html; charset=windows-1252\"/></head><body><h1>"
    let bytes = Array(head.utf8) + galdhopiggen1252 + Array("</h1>".utf8)
    XCTAssertTrue(DAISYTextDecoder.decode(Data(bytes)).contains(galdhopiggenText))
  }

  func testNCCCharsetMetaWithAttributesInEitherOrder() {
    let head = "<html><head><meta content=\"iso-8859-2\" name=\"ncc:charset\"></head><body><h1>"
    // 0xB1 is "ą" in ISO-8859-2 and "±" in windows-1252, so this proves the declaration was used
    let bytes = Array(head.utf8) + [0xB1] + Array("</h1>".utf8)
    XCTAssertTrue(DAISYTextDecoder.decode(Data(bytes)).contains("\u{0105}"))
  }

  func testValidUTF8WithoutADeclaration() {
    let text = "<h1>Galdhøpiggen — “quoted”</h1>"
    XCTAssertEqual(DAISYTextDecoder.decode(Data(text.utf8)), text)
  }

  func testByteOrderMarksWinOverDeclarations() {
    let text = "<?xml version=\"1.0\" encoding=\"windows-1252\"?><h1>Galdhøpiggen</h1>"
    // UTF-8 with a mark, whatever the declaration says
    let utf8 = Data([0xEF, 0xBB, 0xBF] + Array(text.utf8))
    XCTAssertEqual(DAISYTextDecoder.decode(utf8), text)
    // UTF-16 both ways
    var littleEndian = Data([0xFF, 0xFE])
    var bigEndian = Data([0xFE, 0xFF])
    for unit in text.utf16 {
      littleEndian.append(contentsOf: [UInt8(unit & 0xFF), UInt8(unit >> 8)])
      bigEndian.append(contentsOf: [UInt8(unit >> 8), UInt8(unit & 0xFF)])
    }
    XCTAssertEqual(DAISYTextDecoder.decode(littleEndian), text)
    XCTAssertEqual(DAISYTextDecoder.decode(bigEndian), text)
  }

  func testUTF16WithoutAMark() {
    let text = "<smil><body/></smil>"
    var littleEndian = Data()
    for unit in text.utf16 {
      littleEndian.append(contentsOf: [UInt8(unit & 0xFF), UInt8(unit >> 8)])
    }
    XCTAssertEqual(DAISYTextDecoder.decode(littleEndian), text)
  }

  func testAStrayMarkCharacterIsDropped() {
    // Two marks: the file was saved with one by a tool that kept the one already in the text
    let text = "\u{FEFF}\u{FEFF}<smil/>"
    XCTAssertEqual(DAISYTextDecoder.decode(Data(text.utf8)), "<smil/>")
  }

  func testUnassignedWindows1252BytesDontFail() {
    // 0x81 has no character in windows-1252; it must still decode, as its C1 control
    let decoded = DAISYTextDecoder.decode(Data([0x41, 0x81, 0x80, 0x42]))
    XCTAssertEqual(Array(decoded.unicodeScalars).map(\.value), [0x41, 0x81, 0x20AC, 0x42])
  }

  func testUnknownDeclaredCharsetFallsBack() {
    let bytes = Array("<?xml version=\"1.0\" encoding=\"made-up-charset\"?><h1>".utf8) + galdhopiggen1252 + Array("</h1>".utf8)
    XCTAssertTrue(DAISYTextDecoder.decode(Data(bytes)).contains(galdhopiggenText))
  }

  func testDeclarationLookupStopsAtTheWindow() {
    // A charset mentioned in the text far into the file isn't a declaration
    let padding = String(repeating: "x", count: DAISYTextDecoder.declarationWindow + 10)
    let text = "<html><body>\(padding) charset=iso-8859-2</body></html>"
    XCTAssertNil(DAISYTextDecoder.declaredCharset(in: Array(text.utf8)))
  }
}
