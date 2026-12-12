@testable import AppModel
import Conversion
import CoreGraphics
import DocumentModel
import LayoutAnalysis
import Styles
import Testing

/// The styled conversion with its paragraphs replaced by `count` one-line,
/// full-width ones that stop mid-sentence.
private func unjoinedConversion(count: Int) -> Conversion {
    var conversion = styledConversion()
    let look = BlockStyle(rule: .paragraph, ink: 1, alignment: .margin, width: 1, lineCount: 1)
    conversion.locatedBlocks = (0 ..< count).map { index in
        LocatedBlock(
            .paragraph(["a line that stops in the middle of"]),
            source: BlockSource(page: 0, box: CGRect(x: 0.1, y: 0.05 * Double(index), width: 0.8, height: 0.02)),
            style: look
        )
    }
    return conversion
}

@MainActor
@Suite("ReviewModel style warnings")
struct ReviewStyleWarningTests {
    private let storage = FakeStorage()

    @Test("styles that look as expected have no warning")
    func ordinary() {
        let model = ReviewModel(project: ProjectModel(base: styledConversion(), storage: storage))
        #expect(model.styles?.compactMap { model.warning(of: $0) } == [])
    }

    @Test("a style that looks wrong is marked, judged from the recognized text")
    func unjoinedLines() throws {
        let count = StyleWarning.unjoinedLineMinimum
        let model = ReviewModel(project: ProjectModel(base: unjoinedConversion(count: count), storage: storage))
        let style = try #require(model.styles?.first { $0.type == .paragraph })
        #expect(model.warning(of: style) == .unjoinedLines(count: count))
    }
}
