@testable import AppModel
import Corrections
import LayoutAnalysis
import Testing

/// Where *Undo* and *Redo* take the review. The document is
/// ``projectConversion()``: blocks 0 and 1 on page 0, blocks 2, 3 and 4 and the
/// note text on page 1.
@MainActor
@Suite("ReviewModel undo and redo go to the change")
struct ReviewUndoNavigationTests {
    /// The page in view and the block in focus.
    private struct Focus: Equatable {
        var page: Int
        var item: ReviewModel.ItemID?
    }

    private let sources = projectConversion().locatedBlocks.map(\.source)

    private func review() -> ReviewModel {
        ReviewModel(project: ProjectModel(base: projectConversion()))
    }

    private func focus(of model: ReviewModel) -> Focus {
        Focus(page: model.pageIndex, item: model.selectedItemID)
    }

    private func edit(_ item: ReviewModel.ItemID, to text: String, in model: ReviewModel) {
        model.select(itemID: item)
        model.beginEditing()
        model.draft = text
        model.commitEditing()
    }

    private func split(_ item: ReviewModel.ItemID, at offset: Int, in model: ReviewModel) {
        model.select(itemID: item)
        model.beginEditing()
        model.splitEditing(atDraftOffset: offset)
    }

    /// Makes `change`, then undoes and redoes it, each time from `page` with
    /// nothing selected, and checks where that led.
    private func expect(
        from page: Int, undo: Focus, redo: Focus, sourceLocation: SourceLocation = #_sourceLocation,
        _ change: (ReviewModel) -> Void
    ) {
        let model = review()
        change(model)
        model.goToPage(page)
        model.undo()
        #expect(focus(of: model) == undo, "undo", sourceLocation: sourceLocation)
        model.goToPage(page)
        model.redo()
        #expect(focus(of: model) == redo, "redo", sourceLocation: sourceLocation)
    }

    // MARK: One block

    @Test("a type")
    func type() {
        let changed = Focus(page: 1, item: .block(4))
        expect(from: 0, undo: changed, redo: changed) {
            $0.select(itemID: .block(4))
            $0.setSelectedType(.heading(level: 2))
        }
    }

    @Test("a text")
    func text() {
        let changed = Focus(page: 1, item: .block(3))
        expect(from: 0, undo: changed, redo: changed) { edit(.block(3), to: "Title 2", in: $0) }
    }

    @Test("the text of a note")
    func noteText() {
        let changed = Focus(page: 1, item: .note("note-1"))
        expect(from: 0, undo: changed, redo: changed) { edit(.note("note-1"), to: "Fixed.", in: $0) }
    }

    @Test("an ignored block is shown again by undo, and as ignored by redo")
    func ignoredBlock() {
        expect(from: 1, undo: Focus(page: 0, item: .block(1)), redo: Focus(page: 0, item: .ignored(0))) {
            $0.select(itemID: .block(1))
            $0.setSelectedType(.ignored)
        }
    }

    @Test("the block is gone to even when the one selected before had the same identifier")
    func sameIdentifier() {
        let model = review()
        model.select(itemID: .block(1))
        model.setSelectedType(.ignored)
        // Without the ignored block, the first block of page 1 is number 1.
        model.goToPage(1)
        model.select(itemID: .block(1))
        model.undo()
        #expect(focus(of: model) == Focus(page: 0, item: .block(1)))
        #expect(model.selectedItem?.anchor == BlockAnchor(sources[1]))
    }

    // MARK: Merging and splitting

    @Test("a merge: the block that took the other in")
    func merge() {
        let changed = Focus(page: 1, item: .block(2))
        expect(from: 0, undo: changed, redo: changed) {
            $0.select(itemID: .block(2))
            $0.mergeSelectedWithNext()
        }
    }

    @Test("a merge across pages seen from the second page: each time the block that is there")
    func mergeAcrossPages() {
        // Merged, the block starts on page 0 and a part of it lies on page 1.
        expect(from: 1, undo: Focus(page: 1, item: .block(2)), redo: Focus(page: 1, item: .block(1))) {
            $0.select(itemID: .block(1))
            $0.mergeSelectedWithNext()
        }
        let first = Focus(page: 0, item: .block(1))
        expect(from: 0, undo: first, redo: first) {
            $0.select(itemID: .block(1))
            $0.mergeSelectedWithNext()
        }
    }

    @Test("a split: the whole block, and its first part, however small", arguments: [4, 12])
    func split(offset: Int) {
        let changed = Focus(page: 1, item: .block(4))
        expect(from: 0, undo: changed, redo: changed) { split(.block(4), at: offset, in: $0) }
    }

    @Test("a split of a note text: the note, however short it became", arguments: [2, 8])
    func splitNote(offset: Int) {
        let changed = Focus(page: 1, item: .note("note-1"))
        expect(from: 0, undo: changed, redo: changed) { split(.note("note-1"), at: offset, in: $0) }
    }

    @Test("steps in a row are followed through blocks that a merge, a split and ignoring moved")
    func stepsInARow() {
        let model = review()
        split(.block(0), at: 5, in: model)
        model.select(itemID: .block(2))
        model.mergeSelectedWithNext()
        model.select(itemID: .block(3))
        model.setSelectedType(.ignored)
        edit(.block(3), to: "Again.", in: model)

        var undone: [Focus] = []
        while model.canUndo {
            model.undo()
            undone.append(focus(of: model))
        }
        #expect(undone == [
            Focus(page: 1, item: .block(3)), Focus(page: 1, item: .block(3)), Focus(page: 1, item: .block(3)),
            Focus(page: 0, item: .block(0)),
        ])
        var redone: [Focus] = []
        while model.canRedo {
            model.redo()
            redone.append(focus(of: model))
        }
        #expect(redone == [
            Focus(page: 0, item: .block(0)), Focus(page: 0, item: .block(2)), Focus(page: 1, item: .ignored(0)),
            Focus(page: 1, item: .block(3)),
        ])
    }

    // MARK: Several blocks

    private func setType(of blocks: [Int], in model: ReviewModel) {
        model.project.setType(.heading(level: 2), for: blocks.map { BlockAnchor(sources[$0]) })
    }

    @Test("several blocks: the one on the page in view, else the first in the document")
    func severalBlocks() {
        let (first, second) = (Focus(page: 0, item: .block(0)), Focus(page: 1, item: .block(3)))
        expect(from: 0, undo: first, redo: first) { setType(of: [3, 0], in: $0) }
        expect(from: 1, undo: second, redo: second) { setType(of: [3, 0], in: $0) }
        let notInView = Focus(page: 1, item: .block(2))
        expect(from: 0, undo: notInView, redo: notInView) { setType(of: [4, 2], in: $0) }
    }

    @Test("a selected block that is among those that changed stays selected")
    func selectedBlockChanged() {
        let model = review()
        setType(of: [2, 4], in: model)
        model.select(itemID: .block(4))
        model.undo()
        #expect(focus(of: model) == Focus(page: 1, item: .block(4)))
    }

    // MARK: Staying

    @Test("a change of the whole document leaves the page and the selection")
    func wholeDocument() {
        let changes: [(ProjectModel) -> Void] = [
            { $0.replaceWord("Журавeль", with: "Журавель") }, { $0.ignoreWord("Журавeль") },
            // A correction whose block the document does not have.
            { $0.setType(.ignored, for: projectAnchor(1, 0.01)) },
        ]
        for change in changes {
            let model = review()
            change(model.project)
            model.select(itemID: .block(0))
            model.undo()
            #expect(focus(of: model) == Focus(page: 0, item: .block(0)))
            model.redo()
            #expect(focus(of: model) == Focus(page: 0, item: .block(0)))
        }
    }

    @Test("with nothing to undo or redo the page and the selection stay")
    func nothingToUndo() {
        let model = review()
        model.select(itemID: .block(3))
        model.undo()
        model.redo()
        #expect(focus(of: model) == Focus(page: 1, item: .block(3)))
    }
}
