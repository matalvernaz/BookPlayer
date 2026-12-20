//
//  DAISYFixtures.swift
//  BookPlayerTests
//
//  Copyright © 2026 BookPlayer LLC. All rights reserved.
//

import Foundation

/// Hand-made DAISY books for the parser tests (fork). They copy the quirks of the public sample books we
/// tested against (the DAISY Consortium's "Climbing the Highest Mountain" for 2.02, DAISY India's "Are You
/// Ready?" for DAISY 3) without their content. Audio files are empty: the parser never opens them.
enum DAISYFixtures {
  /// Writes files under a new temporary folder and returns it. Text is written as UTF-8 unless given as Data.
  static func makeFolder(_ files: [String: Any]) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("daisy-\(UUID().uuidString)", isDirectory: true)
    for (path, content) in files {
      let url = root.appendingPathComponent(path)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      let data: Data
      if let given = content as? Data {
        data = given
      } else if let text = content as? String {
        data = Data(text.utf8)
      } else {
        data = Data()
      }
      try data.write(to: url)
    }
    return root
  }

  static func windows1252(_ text: String) -> Data {
    text.data(using: .windowsCP1252)!
  }

  static let emptyAudio = Data()

  // MARK: - DAISY 2.02, after "Climbing the Highest Mountain"

  /// SMIL files are named so their alphabetical order (a, b, c, d, e) isn't the reading order (c, a, e, b, d),
  /// and so are the audio files (bagw0014, bagw001A, bagw001B, bagw0002, bagw0010), as in the sample.
  static let mountainsNCC = """
    <?xml version="1.0" encoding="windows-1252"?>
    <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
    <html xmlns="http://www.w3.org/1999/xhtml">
    <head>
    <title>Climbing the Highest Mountain</title>
    <meta name="dc:title" content="Climbing the Highest Mountain"/>
    <meta name="dc:creator" content="Per Sennels"/>
    <meta name="dc:identifier" content="skipdemo-amsterdam"/>
    <meta name="dc:language" content="en" scheme="ISO 639"/>
    <meta name="ncc:narrator" content="Joan Dahm-Simonsen"/>
    <meta name="ncc:setInfo" content="1 of 1"/>
    <meta name="ncc:multimediaType" content="audioNcc"/>
    <meta name="ncc:totalTime" content="00:05:27"/>
    <meta name="ncc:charset" content="windows-1252"/>
    </head>
    <body>
    <h1 class="title" id="h_1"><a href="c.smil#t_1">Climbing the Highest Mountain</a></h1>
    <span class="optional-prodnote" id="pn_1"><a href="c.smil#t_2">About this digital talking book</a></span>
    <span class="page-normal" id="p_1"><a href="c.smil#t_3">1</a></span>
    <h1 id="h_2"><a href="a.smil#t_4">Chapter 1: The Norwegian mountains</a></h1>
    <h2 id="h_3"><a href="e.smil#t_5">1.1 How and when did they get there?</a></h2>
    <span class="page-normal" id="p_2"><a href="e.smil#t_6">2</a></span>
    <span class="sidebar" id="sb_1"><a href="e.smil#t_7">Sidebar 1: How old is a mountain?</a></span>
    <h3 id="h_4"><a href="b.smil#t_8">1.3 The \u{201C}Galdh\u{00F8}piggen\u{201D}</a></h3>
    <H1 ID=h_5><A HREF=D.SMIL#t_9>Chapter 2: Travelling to Norway</A></H1>
    </body>
    </html>
    """

  static let mountainsMaster = """
    <?xml version="1.0" encoding="windows-1252"?>
    <!DOCTYPE smil PUBLIC "-//W3C//DTD SMIL 1.0//EN" "http://www.w3.org/TR/REC-smil/SMIL10.dtd">
    <smil><head><meta name="dc:format" content="Daisy 2.02"/></head><body>
    <ref title="Climbing the Highest Mountain" src="c.smil" id="h_1"/>
    <ref title="Chapter 1" src="a.smil" id="h_2"/>
    <ref title="1.1" src="e.smil" id="h_3"/>
    <ref title="1.3" src="b.smil" id="h_4"/>
    <ref title="Chapter 2" src="d.smil" id="h_5"/>
    </body></smil>
    """

  /// The title, a producer's note, page 1 and the text after it
  static let mountainsC = """
    <?xml version="1.0" encoding="windows-1252"?>
    <smil><head><meta name="dc:format" content="Daisy 2.02"/></head><body><seq dur="20.5s">
    <par endsync="last"><text src="ncconlydemo.html#h_1" id="t_1"/><audio src="bagw0014.mp3" clip-begin="npt=0.000s" clip-end="npt=3.500s" id="a_1"/></par>
    <par endsync="last" system-required="prodnote-on"><text src="ncconlydemo.html#pn_1" id="t_2"/><audio src="bagw0014.mp3" clip-begin="npt=3.500s" clip-end="npt=9.000s" id="a_2"/></par>
    <par endsync="last" system-required="pagenumber-on"><text src="ncconlydemo.html#p_1" id="t_3"/><audio src="bagw0014.mp3" clip-begin="npt=9.000s" clip-end="npt=10.000s" id="a_3"/></par>
    <par endsync="last"><text src="ncconlydemo.html#p_1" id="x_1"/><audio src="bagw0014.mp3" clip-begin="npt=10.000s" clip-end="npt=20.5s" id="a_4"/></par>
    </seq></body></smil>
    """

  static let mountainsA = """
    <smil><body><seq>
    <par endsync="last"><text src="ncconlydemo.html#h_2" id="t_4"/><seq><audio src="bagw001A.mp3" clip-begin="npt=0.000s" clip-end="npt=12.250s" id="a_5"/></seq></par>
    </seq></body></smil>
    """

  /// Pars without ids, a page number, a sidebar of two clips with the spec's own broken "ss" time, and
  /// text after it
  static let mountainsE = """
    <smil><body><seq>
    <par endsync="last"><text src="ncconlydemo.html#h_3" id="t_5"/><seq><audio src="bagw001B.mp3" clip-begin="npt=0.000s" clip-end="npt=6.269s"/></seq></par>
    <par endsync="last" system-required="pagenumber-on"><text src="ncconlydemo.html#p_2" id="t_6"/><seq><audio src="bagw001B.mp3" clip-begin="npt=6.269s" clip-end="npt=7.000s"/></seq></par>
    <par endsync="last"><text src="ncconlydemo.html#p_2" id="x_2"/><seq><audio src="bagw001B.mp3" clip-begin="npt=7.000s" clip-end="npt=16.400s"/></seq></par>
    <par endsync="last" system-required="sidebar-on"><text src="ncconlydemo.html#sb_1" id="t_7"/><seq>
    <audio src="bagw001B.mp3" clip-begin="npt=16.4ss" clip-end="npt=20.000s"/>
    <audio src="bagw001B.mp3" clip-begin="npt=20.000s" clip-end="npt=28.800s"/>
    </seq></par>
    <par endsync="last"><text src="ncconlydemo.html#sb_1" id="x_3"/><seq><audio src="bagw001B.mp3" clip-begin="npt=28.800s" clip-end="npt=40.000s"/></seq></par>
    </seq></body></smil>
    """

  /// An audio element with no clip times plays its whole file
  static let mountainsB = """
    <smil><body><seq>
    <par endsync="last"><text src="ncconlydemo.html#h_4" id="t_8"/><audio src="bagw0002.mp3" id="a_9"/></par>
    </seq></body></smil>
    """

  /// Uppercase tags and attributes, as some old tools wrote them
  static let mountainsD = """
    <SMIL><BODY><SEQ>
    <PAR ENDSYNC=last><TEXT SRC="ncconlydemo.html#h_5" ID="t_9"/><AUDIO SRC="bagw0010.mp3" CLIP-BEGIN="npt=0s" CLIP-END="npt=4s"/></PAR>
    </SEQ></BODY></SMIL>
    """

  static func mountainsFiles(directory: String = "Mountains_skip", includeMaster: Bool = true) -> [String: Any] {
    let prefix = directory.isEmpty ? "" : directory + "/"
    var files: [String: Any] = [
      prefix + "ncc.html": windows1252(mountainsNCC),
      prefix + "c.smil": windows1252(mountainsC),
      prefix + "a.smil": mountainsA,
      prefix + "e.smil": mountainsE,
      prefix + "b.smil": mountainsB,
      prefix + "d.smil": mountainsD,
      prefix + "default.css": "h1 { }",
      prefix + "bagw0014.mp3": emptyAudio,
      prefix + "bagw001A.mp3": emptyAudio,
      prefix + "bagw001B.mp3": emptyAudio,
      prefix + "bagw0002.mp3": emptyAudio,
      prefix + "bagw0010.mp3": emptyAudio,
    ]
    if includeMaster {
      files[prefix + "master.smil"] = windows1252(mountainsMaster)
    }
    return files
  }

  // MARK: - DAISY 3, after "Are You Ready?"

  static let readyOPF = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE package PUBLIC "+//ISBN 0-9673008-1-9//DTD OEB 1.2 Package//EN" "http://openebook.org/dtds/oeb-1.2/oebpkg12.dtd">
    <package xmlns="http://openebook.org/namespaces/oeb-package/1.0/" unique-identifier="uid">
    <metadata>
    <dc-metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:Format>ANSI/NISO Z39.86-2005</dc:Format>
    <dc:Language>en-IN</dc:Language>
    <dc:Creator>WikiHow</dc:Creator>
    <dc:Publisher>DAISY India</dc:Publisher>
    <dc:Title>ARE YOU READY?</dc:Title>
    <dc:Identifier>5078727220897727718</dc:Identifier>
    <dc:Identifier id="uid">AUTO-UID-4767990567747899000</dc:Identifier>
    </dc-metadata>
    <x-metadata>
    <meta content="audioFullText" name="dtb:multimediaType"/>
    <meta content="DAISY Pipeline Narrator" name="dtb:narrator"/>
    <meta content="0:50:27.083" name="dtb:totalTime"/>
    </x-metadata>
    </metadata>
    <manifest>
    <item href="speechgen0001.smil" id="smil-1" media-type="application/smil"/>
    <item href="speechgen0002.smil" id="smil-2" media-type="application/smil"/>
    <item href="speechgen0003.smil" id="smil-3" media-type="application/smil"/>
    <item href="speechgen.ncx" id="ncx" media-type="application/x-dtbncx+xml"/>
    <item href="speechgen0001.mp3" id="mp3-1" media-type="audio/mpeg"/>
    <item href="speechgen0002.mp3" id="mp3-2" media-type="audio/mpeg"/>
    <item href="speechgen0003.mp3" id="mp3-3" media-type="audio/mpeg"/>
    </manifest>
    <spine>
    <itemref idref="smil-1"/>
    <itemref idref="smil-2"/>
    <itemref idref="smil-3"/>
    </spine>
    </package>
    """

  static let readyNCX = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE ncx PUBLIC "-//NISO//DTD ncx 2005-1//EN" "http://www.daisy.org/z3986/2005/ncx-2005-1.dtd">
    <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="en-IN">
    <head>
    <meta content="AUTO-UID-4767990567747899000" name="dtb:uid"/>
    <meta content="3" name="dtb:depth"/>
    <smilCustomTest bookStruct="PAGE_NUMBER" defaultState="false" id="pagenum" override="visible"/>
    </head>
    <docTitle><text>ARE YOU READY?</text></docTitle>
    <docAuthor><text>WikiHow</text></docAuthor>
    <navMap id="navMap">
    <navPoint class="h1" id="ncx-1" playOrder="1">
    <navLabel><text>A SHORT MANUAL ON DISASTER PREPAREDNESS
    </text><audio clipBegin="0:00:00" clipEnd="0:00:05.939" src="speechgen0002.mp3"/></navLabel>
    <content src="speechgen0002.smil#tcp3"/>
    <navPoint class="h2" id="ncx-3" playOrder="3">
    <navLabel><text>CONTENTS</text></navLabel>
    <content src="speechgen0003.smil#tcp13"/>
    <navPoint class="h3" id="ncx-4" playOrder="4">
    <navLabel><text>Steps</text></navLabel>
    <content src="speechgen0003.smil#text14"/>
    </navPoint>
    </navPoint>
    </navPoint>
    <navPoint class="h1" id="ncx-9" playOrder="9">
    <navLabel><text>Title page</text></navLabel>
    <content src="speechgen0001.smil"/>
    </navPoint>
    </navMap>
    <pageList id="page">
    <pageTarget class="pagenum" id="ncx-2" playOrder="2" type="normal" value="1">
    <navLabel><text>1</text></navLabel><content src="speechgen0002.smil#tcp9"/>
    </pageTarget>
    <pageTarget class="pagenum" id="ncx-5" playOrder="5" type="front" value="ii">
    <navLabel><text>ii</text></navLabel><content src="speechgen0003.smil#tcp15"/>
    </pageTarget>
    </pageList>
    </ncx>
    """

  static let readySMIL1 = """
    <?xml version="1.0" encoding="UTF-8"?>
    <smil xmlns="http://www.w3.org/2001/SMIL20/"><body><seq id="mseq">
    <par id="tcp1"><text src="AreYouReadyV3.xml#dtb1"/><audio clipBegin="0:00:00" clipEnd="0:00:02.029" src="speechgen0001.mp3"/></par>
    <par id="tcp2"><text src="AreYouReadyV3.xml#dtb2"/><audio clipBegin="0:00:02.029" clipEnd="0:00:04.878" src="speechgen0001.mp3"/></par>
    </seq></body></smil>
    """

  /// A blockquote seq of pars, and a page number marked with customTest
  static let readySMIL2 = """
    <?xml version="1.0" encoding="UTF-8"?>
    <smil xmlns="http://www.w3.org/2001/SMIL20/">
    <head><customAttributes><customTest defaultState="false" id="pagenum" override="visible"/></customAttributes></head>
    <body><seq dur="0:00:35.388" fill="remove" id="mseq">
    <par id="tcp3"><text id="text3" src="AreYouReadyV3.xml#dtb3"/><audio clipBegin="0:00:00" clipEnd="0:00:05.939" src="speechgen0002.mp3"/></par>
    <seq class="blockquote" end="DTBuserEscape;tcp5.end" fill="remove" id="tcs1">
    <par id="tcp4"><text id="text4" src="AreYouReadyV3.xml#dtb5"/><audio clipBegin="0:00:05.939" clipEnd="0:00:13.931" src="speechgen0002.mp3"/></par>
    <par id="tcp5"><text id="text5" src="AreYouReadyV3.xml#dtb6"/><audio clipBegin="0:00:13.931" clipEnd="0:00:24.247" src="speechgen0002.mp3"/></par>
    </seq>
    <par id="tcp8"><text id="text8" src="AreYouReadyV3.xml#rId62"/><audio clipBegin="0:00:24.247" clipEnd="0:00:27.571" src="speechgen0002.mp3"/></par>
    <par customTest="pagenum" id="tcp9"><text id="text9" src="AreYouReadyV3.xml#p1"/><audio clipBegin="0:00:27.571" clipEnd="0:00:28.2" src="speechgen0002.mp3"/></par>
    <par id="tcp10"><text id="text10" src="AreYouReadyV3.xml#dtb9"/><audio clipBegin="0:00:28.2" clipEnd="0:00:35.388" src="speechgen0002.mp3"/></par>
    </seq></body></smil>
    """

  static let readySMIL3 = """
    <?xml version="1.0" encoding="UTF-8"?>
    <smil xmlns="http://www.w3.org/2001/SMIL20/"><body><seq id="mseq">
    <par id="tcp13"><text id="text13" src="AreYouReadyV3.xml#dtb13"/><audio clipBegin="0:00:00" clipEnd="0:00:04.065" src="speechgen0003.mp3"/></par>
    <par id="tcp14"><text id="text14" src="AreYouReadyV3.xml#dtb14"/><audio clipBegin="0:00:04.065" clipEnd="0:00:20" src="speechgen0003.mp3"/></par>
    <par customTest="pagenum" id="tcp15"><text id="text15" src="AreYouReadyV3.xml#p2"/><audio clipBegin="0:00:20" clipEnd="0:00:21" src="speechgen0003.mp3"/></par>
    <par id="tcp16"><text id="text16" src="AreYouReadyV3.xml#dtb16"/><audio clipBegin="0:00:21" clipEnd="0:00:30" src="speechgen0003.mp3"/></par>
    </seq></body></smil>
    """

  static func readyFiles(directory: String = "Are_you_ready_z3986") -> [String: Any] {
    let prefix = directory.isEmpty ? "" : directory + "/"
    return [
      prefix + "speechgen.opf": readyOPF,
      prefix + "speechgen.ncx": readyNCX,
      prefix + "speechgen0001.smil": readySMIL1,
      prefix + "speechgen0002.smil": readySMIL2,
      prefix + "speechgen0003.smil": readySMIL3,
      prefix + "AreYouReadyV3.xml": "<dtbook/>",
      prefix + "speechgen0001.mp3": emptyAudio,
      prefix + "speechgen0002.mp3": emptyAudio,
      prefix + "speechgen0003.mp3": emptyAudio,
    ]
  }

  // MARK: - Small books for single behaviours

  /// A protected DAISY 2.02 book, "Locked", in `directory`: refused at import
  static func lockedBookFiles(directory: String) -> [String: Any] {
    [
      directory + "/ncc.html": "<html><head><meta name=\"dc:title\" content=\"Locked\"/></head><body><h1><a href=\"s.smil#p1\">One</a></h1></body></html>",
      directory + "/s.smil": "<smil><body><seq>" + par("p1", "a.mp3", "0", "5") + "</seq></body></smil>",
      directory + "/a.mp3": emptyAudio,
      directory + "/book.ppf": "protected",
    ]
  }

  /// A DAISY 2.02 book of one NCC and the given SMIL files (name → body content, wrapped in smil/body/seq)
  static func tinyBook(ncc body: String, smil: [String: String], audio: [String], extra: [String: Any] = [:], head: String = "") -> [String: Any] {
    var files: [String: Any] = [
      "ncc.html": "<html><head><meta name=\"dc:title\" content=\"Tiny\"/>\(head)</head><body>\(body)</body></html>"
    ]
    for (name, content) in smil {
      files[name] = "<smil><body><seq>\(content)</seq></body></smil>"
    }
    for name in audio {
      files[name] = emptyAudio
    }
    files.merge(extra) { _, new in new }
    return files
  }

  /// A par with one clip, for tinyBook
  static func par(_ id: String, _ file: String, _ begin: String, _ end: String?, attributes: String = "") -> String {
    let endAttribute = end.map { " clip-end=\"npt=\($0)s\"" } ?? ""
    return "<par id=\"\(id)\" \(attributes)><text src=\"x.html#\(id)\"/><audio src=\"\(file)\" clip-begin=\"npt=\(begin)s\"\(endAttribute)/></par>"
  }
}
