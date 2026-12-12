import Conversion
import CoreGraphics
import Corrections
import DocumentModel
import Foundation
import LayoutAnalysis
import Observation

public extension ReviewModel {
    /// The longest start of a block's text shown to recognize a candidate.
    private static let candidateTextLength = 80

    // MARK: - Corrections

    /// Whether a correction can be taken back.
    var canUndo: Bool {
        project.canUndo
    }

    /// Takes back the last correction.
    func undo() {
        guard project.canUndo else { return }
        changeProject { $0.undo() }
    }

    /// Whether an undone correction can be applied again.
    var canRedo: Bool {
        project.canRedo
    }

    /// Brings back the correction taken back last by ``undo()``.
    func redo() {
        guard project.canRedo else { return }
        changeProject { $0.redo() }
    }

    /// Gives the selected block a type. A note has none, and a figure can
    /// only be ignored. When a paragraph and a heading are swapped, similar
    /// blocks are offered the same change in ``proposal``.
    func setSelectedType(_ type: BlockType) {
        guard let item = selectedItem else { return }
        switch item.kind {
        case .note: return
        case .figure where type != .ignored: return
        default: break
        }
        changeProject { $0.setType(type, for: item.anchor) }
        guard type != .ignored, let before = item.textType, before != type else { return }
        let candidates = project.similarBlocks(like: item.anchor, thatAre: before).map(candidate)
        if !candidates.isEmpty {
            proposal = .type(type, candidates: candidates)
        }
    }

    /// Gives the selected block the type it was recognized with, which for
    /// an ignored block brings it back into the document.
    func resetSelectedType() {
        guard let item = selectedItem, !item.kind.isNote else { return }
        changeProject { $0.resetType(for: item.anchor) }
    }

    /// The blocks offered by a type proposal; empty for any other.
    var proposalCandidates: [Candidate] {
        if case let .type(_, candidates) = proposal {
            candidates
        } else {
            []
        }
    }

    /// Applies the proposed type to the blocks in `chosen`, as one step to
    /// undo, and ends the proposal. Choosing none only dismisses it.
    func acceptTypeProposal(for chosen: Set<BlockAnchor>) {
        guard case let .type(type, candidates) = proposal else { return }
        let anchors = candidates.map(\.anchor).filter(chosen.contains)
        guard !anchors.isEmpty else {
            dismissProposal()
            return
        }
        changeProject(keepsEditor: true) { $0.setType(type, for: anchors) }
    }

    /// Applies the proposed type to every candidate.
    func acceptTypeProposalForAll() {
        acceptTypeProposal(for: Set(proposalCandidates.map(\.anchor)))
    }

    /// Replaces the proposed word everywhere, as one step to undo, and ends
    /// the proposal.
    func acceptWordProposal() {
        guard case let .word(find, replacement, _) = proposal else { return }
        changeProject(keepsEditor: true) { $0.replaceWord(find, with: replacement) }
    }

    /// Drops the pending proposal without applying it.
    func dismissProposal() {
        proposal = nil
    }

    // MARK: Editing text

    /// Whether a block or note text is open in the editor.
    var isEditing: Bool {
        editingItemID != nil
    }

    /// Opens the selected block or note text for editing, with ``draft`` set
    /// to its text. A block left out of the document cannot be edited.
    func beginEditing() {
        guard let item = selectedItem, item.kind != .ignored else { return }
        draft = item.editableText
        editingItemID = item.id
    }

    /// Closes the editor and discards the draft.
    func cancelEditing() {
        editingItemID = nil
    }

    /// Records ``draft`` as the text of the block being edited. Nothing is
    /// recorded when the text did not change. When the change is one fixed
    /// word that stands elsewhere too, replacing it everywhere is offered in
    /// ``proposal``.
    func commitEditing() {
        guard let id = editingItemID, let item = currentPage?.items.first(where: { $0.id == id }) else {
            editingItemID = nil
            return
        }
        let new = String(editorText: draft)
        guard new != item.canonicalText else {
            cancelEditing()
            return
        }
        setText(new, of: item)
    }

    // MARK: Merging and splitting

    /// Whether the selected block and the one after it in the document are both
    /// headings or paragraphs, so that they can be merged.
    var canMergeSelectedWithNext: Bool {
        mergePair() != nil
    }

    /// Merges the block after the selected one into it: one block with both
    /// texts and the selected block's type. Undo splits them back as they
    /// were.
    func mergeSelectedWithNext() {
        guard let (first, second) = mergePair() else { return }
        changeProject { $0.merge(first, with: second) }
    }

    /// Whether the block being edited can be split at a position of the
    /// text: its text has to be as recognized and unchanged in the editor.
    var canSplitEditing: Bool {
        guard let item = editingItem, item.textType != nil || item.kind.isNote else { return false }
        return draft == item.editableText && project.canSplit(item.anchor, showing: item.canonicalText)
    }

    /// Cuts the block being edited in two after the first `offset`
    /// characters of the editor's text, which is where the user put the
    /// cursor. The spaces at the cut are dropped; each part can then get a
    /// type of its own. The first part stays selected. A cut that leaves
    /// nothing on one side is refused: the editor closes and nothing is recorded.
    func splitEditing(atDraftOffset offset: Int) {
        guard canSplitEditing, let item = editingItem else { return }
        let canonicalOffset = String(editorText: String(draft.prefix(offset))).count
        guard changeProject({ $0.split(item.anchor, at: canonicalOffset, of: item.canonicalText) }) else { return }
        if item.kind.isNote {
            select(itemID: item.id)
            return
        }
        // The first part starts where the block did, in a smaller box.
        if let first = project.conversion.locatedBlocks.startingAt(item.anchor) {
            select(itemID: .block(first.position))
        }
    }

    private var editingItem: Item? {
        currentPage?.items.first { $0.id == editingItemID }
    }

    private func mergePair() -> (BlockAnchor, BlockAnchor)? {
        guard case let .block(index) = selectedItemID else { return nil }
        let blocks = project.conversion.locatedBlocks
        guard blocks.indices.contains(index + 1), blocks[index].block.isText, blocks[index + 1].block.isText
        else { return nil }
        return (BlockAnchor(blocks[index].source), BlockAnchor(blocks[index + 1].source))
    }

    internal func candidate(_ anchor: BlockAnchor) -> Candidate {
        let text = pages.indices.contains(anchor.page)
            ? pages[anchor.page].items.first { $0.anchor == anchor }?.runs.map(\.text).joined() ?? ""
            : ""
        return Candidate(anchor: anchor, page: anchor.page, text: String(text.prefix(Self.candidateTextLength)))
    }
}

extension ReviewModel {
    /// The one way a command changes the project: closes the editor, drops the
    /// pending proposal and makes the change. The project then tells the
    /// review to rebuild, so the pages are up to date when this returns and a
    /// command can offer its own ``proposal``.
    ///
    /// - Parameter keepsEditor: Leaves the editor open with its unsaved text,
    ///   for a change that is not about the block being edited.
    @discardableResult
    func changeProject<Outcome>(keepsEditor: Bool = false, _ change: (ProjectModel) -> Outcome) -> Outcome {
        if !keepsEditor {
            cancelEditing()
        }
        proposal = nil
        return change(project)
    }

    /// Records `text` (canonical form) as the text of `item`. When that fixed
    /// one word that stands elsewhere too, replacing it everywhere is offered
    /// in ``proposal``.
    func setText(_ text: String, of item: Item) {
        changeProject(keepsEditor: item.id != editingItemID) { $0.setText(text, for: item.anchor) }
        guard let word = WordReplacement.singleWordChange(from: item.canonicalText, to: text) else { return }
        let count = WordReplacement.occurrences(of: word.old, in: project.conversion)
        if count > 0 {
            proposal = .word(find: word.old, replacement: word.new, occurrences: count)
        }
    }
}

private extension Block {
    var isText: Bool {
        if case .figure = self {
            false
        } else {
            true
        }
    }
}
