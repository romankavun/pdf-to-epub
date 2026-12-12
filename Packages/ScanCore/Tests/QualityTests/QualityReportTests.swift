import Conversion
import CoreGraphics
import DocumentModel
import Foundation
import LayoutAnalysis
import Quality
import Testing
import TestSupport

private typealias Segment = QualityReport.Segment

private func made(_ blocks: [Block], notes: [Note] = []) -> Conversion {
    Conversion(madeUpSourcesFor: Document(
        metadata: DocumentMetadata(identifier: "urn:test", title: "T", author: nil, language: "uk"),
        chapters: [Chapter(title: "C", blocks: blocks)],
        notes: notes
    ))
}

@Suite("Quality report: suspicious words")
struct QualityReportWordTests {
    private let conversion = made(
        [
            .heading(level: 1, content: ["Розділ"]),
            .paragraph(["Ось сл0во тут", .noteReference("n"), .emphasis(" і w0rd.")]),
            .figure(Figure(imageID: "f", alternativeText: "", caption: ["Підпис б1ля фото"])),
            .paragraph(["Сл0во знову, сл0во."]),
        ],
        notes: [Note(id: "n", label: "1", content: ["Ось Журавeль."])]
    )

    @Test("a block's text is split at its suspicious words, keeping emphasis and note references")
    func segments() {
        let report = QualityReport(of: conversion, ignoring: [])

        #expect(report.segments(ofBlockAt: 0) == [Segment("Розділ")])
        #expect(report.segments(ofBlockAt: 1) == [
            Segment("Ось "),
            Segment("сл0во", reason: .digitInsideWord),
            Segment(" тут"),
            Segment(.noteReference("n")),
            Segment(.emphasis(" і ")),
            Segment(.emphasis("w0rd"), reason: .digitInsideWord),
            Segment(.emphasis(".")),
        ])
    }

    @Test("captions and note texts are split like any text")
    func captionsAndNotes() {
        let report = QualityReport(of: conversion, ignoring: [])

        #expect(report.segments(ofBlockAt: 2) == [
            Segment("Підпис "), Segment("б1ля", reason: .digitInsideWord), Segment(" фото"),
        ])
        #expect(report.segments(ofNoteAt: 0) == [
            Segment("Ось "), Segment("Журавeль", reason: .mixedScript), Segment("."),
        ])
    }

    @Test("the total counts the words of blocks, captions and note texts")
    func total() {
        #expect(QualityReport(of: conversion, ignoring: []).suspiciousWords == 6)
    }

    @Test("an ignored word is neither flagged nor counted, in any case, anywhere")
    func ignoredWords() {
        let report = QualityReport(of: conversion, ignoring: ["сл0во", "журавeль"])

        #expect(report.suspiciousWords == 2)
        #expect(report.segments(ofBlockAt: 3) == [Segment("Сл0во знову, сл0во.")])
        #expect(report.segments(ofNoteAt: 0) == [Segment("Ось Журавeль.")])
        #expect(report.segments(ofBlockAt: 1).filter { $0.reason != nil }
            == [Segment(.emphasis("w0rd"), reason: .digitInsideWord)])
    }

    @Test("ignoring a word leaves longer words that contain it flagged")
    func ignoresWholeWords() {
        let report = QualityReport(of: conversion, ignoring: ["сл0"])
        #expect(report.suspiciousWords == 6)
    }

    @Test("a document without text has nothing to report")
    func empty() {
        let report = QualityReport(of: made([]), ignoring: [])
        #expect(report.suspiciousWords == 0)
        #expect(report.pagesThatMayHaveLostText == 0)
    }
}

private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    CGRect(x: x, y: y, width: width, height: height)
}

private func figure(caption: [Inline] = []) -> Block {
    .figure(Figure(imageID: "f", alternativeText: "", caption: caption))
}

/// Three paragraphs fill x 0.3 to 0.7, y 0.3 to 0.7 of pages 0 to 2, as on a
/// scanned page with wide margins; `blocks` follow from page 3 on.
private func lostTextReport(_ blocks: [(Block, BlockSource)], notes: [BlockSource] = []) -> QualityReport {
    let text = (0 ..< 3).map { page in
        (Block.paragraph(["Text."]), BlockSource(page: page, box: box(0.3, 0.3, 0.4, 0.4)))
    }
    let all = text + blocks
    let document = Document(
        metadata: DocumentMetadata(identifier: "urn:test", title: "T", author: nil, language: "en"),
        chapters: [Chapter(title: "C", blocks: all.map(\.0))],
        notes: notes.indices.map { Note(id: "n\($0)", label: "\($0)", content: ["Note."]) }
    )
    return QualityReport(
        of: Conversion(placing: document, blockSources: all.map(\.1), noteSources: notes), ignoring: []
    )
}

@Suite("Quality report: pages that may have lost their text")
struct QualityReportLostTextTests {
    private let overText = BlockSource(page: 3, box: box(0.32, 0.32, 0.36, 0.36))

    @Test("a lone figure without a caption over the text area may hide a page of text")
    func loneFigure() {
        let report = lostTextReport([(figure(), overText)])

        #expect((0 ..< 4).map { report.mayHideText(blockAt: $0) } == [false, false, false, true])
        #expect(report.pagesThatMayHaveLostText == 1)
    }

    @Test("a caption, other content on the page or a small size answers the doubt")
    func ordinaryFigures() {
        let paragraph = (Block.paragraph(["Text."]), BlockSource(page: 3, box: box(0.3, 0.7, 0.4, 0.02)))
        let note = BlockSource(page: 3, box: box(0.3, 0.7, 0.4, 0.02))
        let small = BlockSource(page: 3, box: box(0.4, 0.4, 0.15, 0.15))

        #expect(lostTextReport([(figure(caption: ["Plate"]), overText)]).pagesThatMayHaveLostText == 0)
        #expect(lostTextReport([(figure(), overText), paragraph]).pagesThatMayHaveLostText == 0)
        #expect(lostTextReport([(figure(), overText)], notes: [note]).pagesThatMayHaveLostText == 0)
        #expect(lostTextReport([(figure(), small)]).pagesThatMayHaveLostText == 0)
    }
}

@Suite("Quality report: quick fixes")
struct QualityReportSuggestionTests {
    @Test("a reason offers the look-alike correction of its word")
    func suggestions() {
        #expect(QualityReport.Reason.mixedScript.suggestion(for: "Журавeль") == "Журавель")
        #expect(QualityReport.Reason.digitInsideWord.suggestion(for: "сл0во") == "слово")
        #expect(QualityReport.Reason.digitInsideWord.suggestion(for: "сл7во") == nil)
    }
}
