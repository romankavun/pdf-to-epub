import Conversion
import CoreGraphics
import DocumentModel
import LayoutAnalysis
@testable import pagescan
import Quality
import Testing

@Suite("Quality summary")
struct QualitySummaryTests {
    private func line(for blocks: [(Block, page: Int)]) -> String {
        let conversion = Conversion(
            metadata: DocumentMetadata(identifier: "urn:test", title: "T", author: nil, language: "en"),
            locatedBlocks: blocks.map { block, page in
                LocatedBlock(block, source: BlockSource(page: page, box: CGRect(x: 0, y: 0, width: 1, height: 1)))
            }
        )
        return QualitySummary.line(for: QualityReport(of: conversion, ignoring: []))
    }

    @Test("prints the suspicious words and the pages that may have lost their text")
    func totals() {
        let picture = Block.figure(Figure(imageID: "f", alternativeText: ""))
        #expect(line(for: [(.paragraph(["The cr3w and the b0at."]), page: 0), (picture, page: 1)])
            == "  suspicious words: 2, pages that may have lost their text: 1")
    }

    @Test("prints zeros when nothing looks wrong")
    func nothingWrong() {
        #expect(line(for: [(.paragraph(["The crew."]), page: 0)])
            == "  suspicious words: 0, pages that may have lost their text: 0")
    }
}
