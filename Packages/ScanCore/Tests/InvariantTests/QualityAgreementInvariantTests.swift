@testable import AppModel
import Conversion
import Corrections
import DocumentModel
import LayoutAnalysis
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

/// The changes a person can make in the review.
private enum Change: CaseIterable {
    case type, resetType, text, quickFix, wordReplacement, merge, split, ignoreWord, undo, redo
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

/// Makes random changes through a review, as a person would.
@MainActor
private struct Person {
    let review: ReviewModel
    let vocabulary: DocumentGenerator

    // Tries `change` on a random block; it may turn out to be impossible there.
    // swiftlint:disable:next cyclomatic_complexity
    func make(_ change: Change, _ random: inout SeededGenerator) {
        review.goToPage(random.int(0 ... review.pages.count - 1))
        if let item = review.currentPage?.items.randomElement(using: &random) {
            review.select(itemID: item.id)
        }
        switch change {
        case .type:
            review.setSelectedType(random.pick([.paragraph, .heading(level: random.int(1 ... 3)), .ignored]))
            if random.chance(0.3) {
                review.acceptTypeProposalForAll()
            }
        case .resetType: review.resetSelectedType()
        case .text: editText(&random)
        case .quickFix: fixFlaggedWord(&random)
        case .wordReplacement:
            // The review offers this only after a fix of one word; the
            // project takes any, and the review has to follow.
            guard let word = review.selectedItem?.runs.first(where: { $0.reason != nil }) else { return }
            review.project.replaceWord(word.text, with: vocabulary.words(&random, count: 1 ... 1))
        case .merge: review.mergeSelectedWithNext()
        case .split:
            review.beginEditing()
            review.splitEditing(atDraftOffset: random.int(0 ... review.draft.count))
        case .ignoreWord:
            guard let (item, run) = flaggedRun(&random) else { return }
            review.ignoreWord(inRunAt: run, of: item.id)
        case .undo: review.undo()
        case .redo: review.redo()
        }
    }

    private func editText(_ random: inout SeededGenerator) {
        review.beginEditing()
        guard review.isEditing else { return }
        var characters = Array(review.draft)
        let start = random.int(0 ... characters.count)
        let end = min(characters.count, start + random.int(0 ... 12))
        characters.replaceSubrange(start ..< end, with: Array(vocabulary.words(&random, count: 1 ... 3)))
        review.draft = String(characters)
        review.commitEditing()
    }

    private func fixFlaggedWord(_ random: inout SeededGenerator) {
        guard let (item, run) = flaggedRun(&random),
              let suggestion = review.suggestion(forRunAt: run, in: item.id) else { return }
        review.replaceRun(at: run, in: item.id, with: suggestion)
        if random.chance(0.5) {
            review.acceptWordProposal()
        }
    }

    /// A suspicious word anywhere in the document.
    private func flaggedRun(_ random: inout SeededGenerator) -> (item: ReviewModel.Item, run: Int)? {
        review.pages.flatMap(\.items).flatMap { item in
            item.runs.indices.filter { item.runs[$0].reason != nil }.map { (item, $0) }
        }.randomElement(using: &random)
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
