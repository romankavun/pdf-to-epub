@testable import AppModel
import Conversion
import Corrections
import Testing
import TestSupport

/// What the generated cases went through, to show that the property was not
/// true for want of anything to disagree about.
private struct Coverage {
    /// Cases that ran to their end without a disagreement.
    var agreedCases = 0
    /// Changes, by kind, that changed the corrections.
    var changes: [Change: Int] = [:]
    /// Steps after which the document had suspicious words, or pages that may
    /// have lost their text.
    var stepsWithSuspiciousWords = 0, stepsWithLostText = 0
    /// Steps that changed one of the two numbers.
    var wordCountMoves = 0, lostTextMoves = 0
    /// Undo and redo steps that flagged a word again or ignored it again.
    var ignoredWordsMovedByHistory = 0
}

/// The two numbers that the review and the summary both show.
private struct Quality: Equatable {
    var suspiciousWords: Int
    var pagesThatMayHaveLostText: Int
}

@MainActor
private extension ReviewModel {
    /// The numbers as a person sees them in the review: counted from the items
    /// on its pages, not taken from a total.
    var shownQuality: Quality {
        var words: [ItemID: Int] = [:]
        for item in pages.flatMap(\.items) {
            words[item.id] = item.runs.count { $0.reason != nil }
        }
        return Quality(
            suspiciousWords: words.values.reduce(0, +),
            pagesThatMayHaveLostText: pages.count(where: \.mayHideText)
        )
    }
}

@MainActor
private extension ProjectModel {
    /// The numbers of the counted summary, from the recognized document and
    /// the corrections alone, so that nothing the models derived and kept can
    /// hide a difference.
    var countedQuality: Quality {
        let summary = ConversionSummary(
            countingWordsOf: corrections.applying(to: base).conversion, ignoring: corrections.ignoredWords
        )
        return Quality(
            suspiciousWords: summary.suspiciousWords, pagesThatMayHaveLostText: summary.pagesThatMayHideText
        )
    }
}

@MainActor
@Suite("Review and summary agree")
struct QualityAgreementInvariantTests {
    private let generator = DocumentGenerator(
        text: .misread, layout: .tidy, maximumBlocks: 12, hasFullPageFigures: true
    )

    @Test("after every change the review and the summary agree on suspicious words and pages that may have lost text")
    func agree() {
        let cases = 200
        var coverage = Coverage()
        Property.check("review and summary agree", cases: cases) { random in
            let project = ProjectModel(base: generator.conversion(&random))
            let review = ReviewModel(project: project)
            try requireAgreement(review, "before any change")
            for step in 0 ..< random.int(1 ... 16) {
                let change = random.pick(Change.allCases)
                let before = (project.corrections, project.countedQuality)
                Person(review: review, vocabulary: generator).make(change, &random)
                try requireAgreement(review, "after \(change) at step \(step)")
                note(change, from: before, of: project, in: &coverage)
            }
            coverage.agreedCases += 1
        }
        // A run cut short by a failure, or of one reproduced case, is not
        // expected to cover everything.
        if coverage.agreedCases >= cases {
            expectNotVacuous(coverage)
        }
    }

    private func requireAgreement(_ review: ReviewModel, _ moment: String) throws {
        let summary = review.project.countedQuality
        try Property.requireEqual(review.shownQuality, summary, "the review's items \(moment)")
        try Property.requireEqual(review.issueCount, summary.suspiciousWords, "the review's total \(moment)")
    }

    private func note(
        _ change: Change, from before: (corrections: CorrectionSet, quality: Quality), of project: ProjectModel,
        in coverage: inout Coverage
    ) {
        let now = project.countedQuality
        coverage.stepsWithSuspiciousWords += now.suspiciousWords > 0 ? 1 : 0
        coverage.stepsWithLostText += now.pagesThatMayHaveLostText > 0 ? 1 : 0
        guard project.corrections != before.corrections else { return }
        coverage.changes[change, default: 0] += 1
        coverage.wordCountMoves += now.suspiciousWords != before.quality.suspiciousWords ? 1 : 0
        coverage.lostTextMoves += now.pagesThatMayHaveLostText != before.quality.pagesThatMayHaveLostText ? 1 : 0
        if change == .undo || change == .redo, project.ignoredWords != before.corrections.ignoredWords {
            coverage.ignoredWordsMovedByHistory += 1
        }
    }

    private func expectNotVacuous(_ coverage: Coverage) {
        for change in Change.allCases {
            #expect(coverage.changes[change, default: 0] > 0, "\(change) never changed a document")
        }
        #expect(coverage.stepsWithSuspiciousWords > 0)
        #expect(coverage.stepsWithLostText > 0)
        #expect(coverage.wordCountMoves > 0)
        #expect(coverage.lostTextMoves > 0)
        #expect(coverage.ignoredWordsMovedByHistory > 0)
    }
}
