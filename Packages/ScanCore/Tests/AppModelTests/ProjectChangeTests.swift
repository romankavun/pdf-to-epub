@testable import AppModel
import Conversion
import Corrections
import DocumentModel
import Foundation
import LayoutAnalysis
import ProjectStore
import Testing

/// Every change of a project reaches what is derived from it: the open review
/// and the summary.
@MainActor
@Suite("Project changes")
struct ProjectChangeTests {
    private let projectURL = URL(fileURLWithPath: "/documents/Sample.scanproject")

    /// The app's model with `projectConversion()` open: two blocks with the
    /// suspicious word "Журавeль".
    private func openedModel() async -> ConversionModel {
        let storage = FakeStorage()
        storage.projects[projectURL] = Project(conversion: projectConversion())
        let model = ConversionModel(pipeline: FakePipeline(), storage: storage)
        model.open(projectURL)
        await model.countingTask?.value
        return model
    }

    private func suspiciousWords(of model: ConversionModel) async -> Int? {
        await model.countingTask?.value
        return model.countedSummary?.suspiciousWords
    }

    @Test("ignoring a word reaches the review and the summary, undo flags it again in both, and redo ignores it again")
    func ignoreUndoRedo() async throws {
        let model = await openedModel()
        let review = try #require(model.makeReview())
        review.goToNextIssue()
        let item = try #require(review.selectedItem)
        let index = try #require(item.runs.firstIndex { $0.reason != nil })
        #expect(review.issueCount == 2)
        #expect(await suspiciousWords(of: model) == 2)

        review.ignoreWord(inRunAt: index, of: item.id)
        #expect(review.issueCount == 0)
        #expect(await suspiciousWords(of: model) == 0)

        review.undo()
        #expect(review.issueCount == 2)
        #expect(await suspiciousWords(of: model) == 2)

        review.redo()
        #expect(review.issueCount == 0)
        #expect(await suspiciousWords(of: model) == 0)
    }

    @Test("a change made on the project itself shows in an open review")
    func directChangeShowsInReview() {
        let project = ProjectModel(base: projectConversion())
        let review = ReviewModel(project: project)

        project.replaceWord("Журавeль", with: "Журавель")
        #expect(review.issueCount == 0)
        project.undo()
        #expect(review.issueCount == 2)
        project.redo()
        #expect(review.issueCount == 0)
    }

    @Test("two reviews of one project both follow it")
    func twoReviews() {
        let project = ProjectModel(base: projectConversion())
        let (first, second) = (ReviewModel(project: project), ReviewModel(project: project))

        first.select(itemID: .block(0))
        first.setSelectedType(.heading(level: 1))

        #expect(first.pages[0].items[0].kind == .heading(level: 1))
        #expect(second.pages[0].items[0].kind == .heading(level: 1))
    }

    @Test("a review that went away is released")
    func releasesReview() {
        let project = ProjectModel(base: projectConversion())
        var review: ReviewModel? = ReviewModel(project: project)
        weak let released = review
        #expect(released != nil)

        review = nil

        #expect(released == nil)
        project.replaceWord("Журавeль", with: "Журавель")
        #expect(project.canUndo)
    }

    @Test("a change of a project that is no longer open does not count the words of the open one again")
    func closedProjectIsNotHeard() async throws {
        let model = await openedModel()
        let closed = try #require(model.project)
        model.open(projectURL)
        await model.countingTask?.value
        #expect(model.project !== closed)

        closed.replaceWord("Журавeль", with: "Журавель")

        // Counting again would have dropped the numbers until it is done.
        #expect(model.countedSummary?.suspiciousWords == 2)
    }
}
