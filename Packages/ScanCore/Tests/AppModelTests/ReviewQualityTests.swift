@testable import AppModel
import Conversion
import CoreGraphics
import Corrections
import DocumentModel
import Foundation
import LayoutAnalysis
import Testing
import TestSupport

private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    CGRect(x: x, y: y, width: width, height: height)
}

/// Text in the middle of each scan, as on a scanned page with wide margins:
/// the text area is x 0.3 to 0.7, y 0.3 to about 0.65.
///
/// - page 0: a heading and a paragraph with a suspicious word;
/// - page 1: a clean paragraph;
/// - page 2: nothing but an uncaptioned figure over the text area;
/// - page 3: a paragraph with a suspicious word, and a captioned figure;
/// - page 4: nothing but a small uncaptioned figure.
private func conversion() -> Conversion {
    let blocks: [Block] = [
        .heading(level: 1, content: ["Part one"]),
        .paragraph(["The cr3w was ready and the ship kept moving."]),
        .paragraph(["The crew was ready and the ship kept moving into the night."]),
        .figure(Figure(imageID: "lost", alternativeText: "", caption: [])),
        .paragraph(["The B6y was ready."]),
        .figure(Figure(imageID: "plate", alternativeText: "", caption: ["Figure one"])),
        .figure(Figure(imageID: "small", alternativeText: "", caption: [])),
    ]
    let document = Document(
        metadata: DocumentMetadata(identifier: "urn:test", title: "T", author: nil, language: "en"),
        chapters: [Chapter(title: "C", blocks: blocks)]
    )
    return Conversion(
        placing: document,
        pageURLs: (1 ... 5).map { URL(fileURLWithPath: "/pages/\($0).png") },
        blockSources: [
            BlockSource(page: 0, box: box(0.3, 0.3, 0.4, 0.02)),
            BlockSource(page: 0, box: box(0.3, 0.35, 0.4, 0.3)),
            BlockSource(page: 1, box: box(0.3, 0.3, 0.4, 0.4)),
            BlockSource(page: 2, box: box(0.32, 0.32, 0.36, 0.32)),
            BlockSource(page: 3, box: box(0.3, 0.3, 0.4, 0.2)),
            BlockSource(page: 3, box: box(0.3, 0.52, 0.4, 0.15)),
            BlockSource(page: 4, box: box(0.4, 0.4, 0.15, 0.15)),
        ]
    )
}

@MainActor
@Suite("Review of OCR quality")
struct ReviewQualityTests {
    @Test("the issue counter counts the page being viewed, lost text included")
    func counterFollowsThePage() {
        // The toolbar once showed the document's number of suspicious words on
        // every page and nothing about the pages that lost their text.
        let model = ReviewModel(conversion: conversion())

        #expect(model.issueCount == 2)
        #expect(model.flaggedItemCount == 3)
        var counts: [Int] = []
        for index in model.pages.indices {
            model.goToPage(index)
            counts.append(model.issueCountOnPage)
        }
        #expect(counts == [1, 0, 1, 1, 0])
    }

    @Test("Next Issue stops at suspicious words and at a page that lost its text, in page order")
    func navigation() {
        let model = ReviewModel(conversion: conversion())
        var visited: [ReviewModel.ItemID?] = []
        for _ in 0 ..< 4 {
            model.goToNextIssue()
            visited.append(model.selectedItemID)
        }
        #expect(visited == [.block(1), .block(3), .block(4), .block(1)])
    }

    @Test("a page with nothing but an uncaptioned figure over the text area may hide text")
    func lostText() throws {
        let model = ReviewModel(conversion: conversion())

        #expect(model.pages.map(\.mayHideText) == [false, false, true, false, false])
        let lost = try #require(model.pages[2].items.first)
        #expect(lost.mayHideText)
        #expect(lost.outline == .unreliable)
        #expect(model.pages[3].items.allSatisfy { !$0.mayHideText })
        #expect(model.pages[4].items.allSatisfy { !$0.mayHideText })
    }

    @Test("an ignored figure is no longer a lost-text stop")
    func ignoredFigure() {
        let model = ReviewModel(conversion: conversion())
        model.select(itemID: .block(3))
        model.setSelectedType(.ignored)

        #expect(!model.pages[2].mayHideText)
        #expect(model.flaggedItemCount == 2)
    }

    @Test("the summary counts suspicious words and pages that may hide text")
    func summary() {
        let summary = ConversionSummary(countingWordsOf: conversion(), ignoring: [])

        #expect(summary.suspiciousWords == 2)
        #expect(summary.pagesThatMayHideText == 1)
    }

    @Test("the lost-text check needs no word count")
    func summaryWithoutWords() {
        let summary = ConversionSummary(conversion())

        #expect(summary.suspiciousWords == 0)
        #expect(summary.pagesThatMayHideText == 1)
    }
}
