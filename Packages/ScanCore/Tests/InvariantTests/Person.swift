@testable import AppModel
import Corrections
import TestSupport

/// The changes a person can make in the review.
enum Change: CaseIterable {
    case type, resetType, text, quickFix, wordReplacement, merge, split, ignoreWord, undo, redo
}

/// Makes random changes through a review, as a person would.
@MainActor
struct Person {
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
