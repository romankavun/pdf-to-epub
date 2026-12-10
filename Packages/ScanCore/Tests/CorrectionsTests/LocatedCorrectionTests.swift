import Conversion
import Corrections
import DocumentModel
import LayoutAnalysis
import Testing

/// The sample conversion with a block style on every block and note, each
/// told apart by its line count: block N has N + 1 lines, the note 9.
private func styledSample() -> Conversion {
    var conversion = sampleConversion()
    for index in conversion.locatedBlocks.indices {
        conversion.locatedBlocks[index].style = BlockStyle(rule: .paragraph, lineCount: index + 1)
    }
    conversion.locatedNotes[0].style = BlockStyle(rule: .noteText, lineCount: 9)
    return conversion
}

@Suite("Corrections on located blocks")
struct LocatedCorrectionTests {
    private let base = styledSample()

    private func lineCounts(_ conversion: Conversion) -> [Int?] {
        conversion.locatedBlocks.map { $0.style?.lineCount }
    }

    @Test("a merged block has no block style; the others keep theirs, in place")
    func mergeDropsStyle() {
        var set = CorrectionSet()
        set.merge(anchor(0, 0.3), with: anchor(1, 0.1), texts: ("", ""))
        let conversion = set.applying(to: base).conversion
        #expect(lineCounts(conversion) == [1, nil, 4, 5])
        #expect(conversion.locatedNotes.map { $0.style?.lineCount } == [9])
    }

    @Test("both parts of a split block have no block style; the others keep theirs, in place")
    func splitDropsStyle() {
        var set = CorrectionSet()
        set.split(anchor(1, 0.5), at: 13, of: "Журавeль again, and Журавeльем too.")
        let conversion = set.applying(to: base).conversion
        #expect(lineCounts(conversion) == [1, 2, 3, 4, nil, nil])
    }

    @Test("a split note keeps no block style, nor does the paragraph cut from it")
    func splitNoteDropsStyle() {
        var set = CorrectionSet()
        set.split(anchor(1, 0.8), at: 5, of: "Note about Журавeль.")
        let conversion = set.applying(to: base).conversion
        #expect(conversion.locatedNotes.map { $0.style?.lineCount } == [nil])
        #expect(lineCounts(conversion) == [1, 2, 3, 4, 5, nil])
    }

    @Test("a retyped or edited block keeps the block style recognition gave it")
    func retypeKeepsStyle() {
        var set = CorrectionSet()
        set.setType(.heading(level: 2), for: anchor(1, 0.1))
        set.setText(from: "Clean text\u{FFFC} goes on.", to: "Clean text\u{FFFC} went on.", for: anchor(0, 0.3))
        let conversion = set.applying(to: base).conversion
        #expect(lineCounts(conversion) == [1, 2, 3, 4, 5])
    }

    @Test("after a split the first part starts where the block did, and the second part follows it")
    func splitFoundByStart() throws {
        var set = CorrectionSet()
        set.split(anchor(1, 0.5), at: 15, of: "Журавeль again, and Журавeльем too.")
        let blocks = set.applying(to: base).conversion.locatedBlocks
        let first = try #require(blocks.startingAt(anchor(1, 0.5)))
        #expect(first.position == 4)
        #expect(first.element.block == .paragraph(["Журавeль again,"]))
        #expect(blocks[first.position + 1].block == .paragraph(["and Журавeльем too."]))
    }
}
