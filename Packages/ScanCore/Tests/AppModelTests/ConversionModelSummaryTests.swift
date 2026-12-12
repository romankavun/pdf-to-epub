@testable import AppModel
import Corrections
import DocumentModel
import Foundation
import LayoutAnalysis
import ProjectStore
import Testing

@MainActor
@Suite("ConversionModel summary")
struct ConversionModelSummaryTests {
    private let storage = FakeStorage()
    private let pipeline = FakePipeline()

    private func finishedModel() async -> ConversionModel {
        let model = ConversionModel(pipeline: pipeline, storage: storage)
        model.open(folder: folder)
        model.start()
        await model.conversionTask?.value
        await model.countingTask?.value
        return model
    }

    private func firstBlock(of model: ConversionModel) throws -> BlockAnchor {
        let project = try #require(model.project)
        return try BlockAnchor(#require(project.conversion.locatedBlocks.first).source)
    }

    @Test("a finished conversion is summarized with its suspicious words counted")
    func countsAfterFinishing() async {
        let model = await finishedModel()
        #expect(model.summary?.paragraphs == 1)
        #expect(model.countedSummary?.suspiciousWords == 0)
    }

    @Test("the summary counts the corrected document")
    func summaryFollowsCorrections() async throws {
        let model = await finishedModel()
        try model.project?.setType(.heading(level: 1), for: firstBlock(of: model))
        #expect(model.summary?.headings == 1)
        #expect(model.summary?.paragraphs == 0)
    }

    @Test("editing an edited block again counts its words again")
    func recountsWhenAnEditIsReplaced() async throws {
        let model = await finishedModel()
        let anchor = try firstBlock(of: model)

        model.project?.setText("Te5t.", for: anchor)
        await model.countingTask?.value
        #expect(model.countedSummary?.suspiciousWords == 1)

        // Still one correction: the edit of the same block is replaced.
        model.project?.setText("Texts.", for: anchor)
        #expect(model.project?.corrections.corrections.count == 1)
        await model.countingTask?.value
        #expect(model.countedSummary?.suspiciousWords == 0)
    }

    @Test("undo counts the words again")
    func recountsOnUndo() async throws {
        let model = await finishedModel()
        try model.project?.setText("Te5t.", for: firstBlock(of: model))
        await model.countingTask?.value

        model.project?.undo()
        await model.countingTask?.value
        #expect(model.countedSummary?.suspiciousWords == 0)
    }

    @Test("an opened project is counted too")
    func countsOpenedProject() async {
        var corrections = CorrectionSet()
        corrections.replaceWord("Text", with: "Te5t")
        let url = URL(fileURLWithPath: "/documents/Sample.scanproject")
        storage.projects[url] = Project(conversion: fakeConversion(), corrections: corrections)
        let model = ConversionModel(pipeline: pipeline, storage: storage)

        model.open(url)
        await model.countingTask?.value

        #expect(model.countedSummary?.suspiciousWords == 1)
    }

    @Test("an opened project is counted without its ignored words")
    func countsWithoutIgnoredWords() async {
        var corrections = CorrectionSet()
        corrections.replaceWord("Text", with: "Te5t")
        let url = URL(fileURLWithPath: "/documents/Sample.scanproject")
        storage.projects[url] = Project(
            conversion: fakeConversion(), corrections: corrections, ignoredWords: ["te5t"]
        )
        let model = ConversionModel(pipeline: pipeline, storage: storage)

        model.open(url)
        await model.countingTask?.value

        #expect(model.countedSummary?.suspiciousWords == 0)
    }

    @Test("a word ignored in the review is left out the next time the words are counted")
    func laterCountLeavesOutIgnoredWord() async throws {
        let model = await finishedModel()
        let anchor = try firstBlock(of: model)
        model.project?.setText("Te5t w0rd.", for: anchor)
        await model.countingTask?.value
        #expect(model.countedSummary?.suspiciousWords == 2)

        model.project?.ignoreWord("Te5t")
        model.project?.setType(.heading(level: 1), for: anchor)
        await model.countingTask?.value

        #expect(model.countedSummary?.suspiciousWords == 1)
    }

    @Test("opening another document forgets the summary")
    func resetForgetsSummary() async {
        let model = await finishedModel()
        model.open(folder: folder)
        #expect(model.summary == nil)
        #expect(model.countedSummary == nil)
    }

    @Test("the review edits the open project")
    func reviewEditsProject() async {
        let model = await finishedModel()
        let review = model.makeReview()
        #expect(review?.project === model.project)
    }
}
