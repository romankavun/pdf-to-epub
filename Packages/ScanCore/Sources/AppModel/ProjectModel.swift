import Conversion
import Corrections
import DocumentModel
import Foundation
import LayoutAnalysis
import Observation
import ProjectStore

/// A document being worked on: the conversion as the pipeline produced it and
/// the user's corrections on top of it.
///
/// The model keeps the two apart on purpose: the corrected conversion is
/// derived from them after every change. The base never changes (ADR 0011).
/// The corrections are written to the project folder after each change with
/// what can be undone and redone (ADR 0015), so closing the app loses nothing.
@MainActor
@Observable
public final class ProjectModel {
    /// The project folder; `nil` for a document that is not saved anywhere, whose
    /// corrections live in memory only.
    public let location: URL?
    /// What the pipeline produced, without corrections.
    public private(set) var base: Conversion
    /// The user's corrections with what can be undone and redone.
    private var history: CorrectionHistory
    /// The document with the corrections applied: what is reviewed and exported.
    public private(set) var conversion: Conversion
    /// Blocks the user left out of the document.
    public private(set) var ignored: [LocatedBlock] = []
    /// Corrections that found nothing to act on in the base; empty unless the
    /// project's files were changed outside the app.
    public private(set) var unapplied: [Correction] = []
    /// Why the last write to disk failed, or `nil` when it succeeded.
    public private(set) var saveError: String?

    private let storage: any ProjectPersisting

    /// Who is told about every change; see ``tell(_:_:)``.
    @ObservationIgnored var listeners: [ProjectListener] = []

    /// Wraps `base` with the corrections in `history`, saving to `location` through `storage`.
    public init(
        base: Conversion,
        history: CorrectionHistory = CorrectionHistory(),
        location: URL? = nil,
        storage: any ProjectPersisting = LiveProjectStorage()
    ) {
        self.base = base
        self.history = history
        self.location = location
        self.storage = storage
        conversion = base
        recompute()
    }

    /// The user's corrections, kept apart from ``base``.
    public var corrections: CorrectionSet {
        history.current
    }

    /// The ignored words, lowercased: the corrections that say so.
    public var ignoredWords: Set<String> {
        corrections.ignoredWords
    }

    /// Whether a correction can be taken back.
    public var canUndo: Bool {
        history.canUndo
    }

    /// Whether an undone correction can be applied again.
    public var canRedo: Bool {
        history.canRedo
    }

    // MARK: - Changes

    /// Gives the block at `anchor` a type.
    public func setType(_ type: BlockType, for anchor: BlockAnchor) {
        setType(type, for: [anchor])
    }

    /// Gives every block at `anchors` a type, as one step to undo.
    public func setType(_ type: BlockType, for anchors: [BlockAnchor]) {
        change { set in
            for anchor in anchors {
                set.setType(type, for: anchor)
            }
        }
    }

    /// Gives the block back the type it was recognized with.
    public func resetType(for anchor: BlockAnchor) {
        change { $0.resetType(for: anchor) }
    }

    /// Sets the text of the block or note at `anchor`. `text` is in the
    /// canonical form (note references as placeholders).
    public func setText(_ text: String, for anchor: BlockAnchor) {
        guard let automatic = automaticText(at: anchor) else { return }
        change { $0.setText(from: automatic, to: text, for: anchor) }
    }

    /// Replaces every whole word `word` in the document with `replacement`.
    public func replaceWord(_ word: String, with replacement: String) {
        change { $0.replaceWord(word, with: replacement) }
    }

    /// Merges the block at `second`, which must follow the block at `first`,
    /// into it: one block with the text of both and the type of the first.
    /// Edits to either are carried over. Returns whether the merge was
    /// possible; both must be headings or paragraphs and neighbours in the
    /// document as it stands.
    @discardableResult
    public func merge(_ first: BlockAnchor, with second: BlockAnchor) -> Bool {
        guard let head = structuredText(at: first), let tail = structuredText(at: second) else { return false }
        var updated = corrections
        updated.merge(first, with: second, texts: (head, tail))
        guard !updated.applying(to: base).unapplied.contains(.merge(first, with: second)) else { return false }
        commit(updated)
        return true
    }

    /// Whether the block at `anchor`, which shows `text`, can be split by a
    /// position in that text: it has to be recognized text as it is, because
    /// the position is only meaningful there. A block the user edited or
    /// whose words a replacement rule changed cannot be split.
    public func canSplit(_ anchor: BlockAnchor, showing text: String) -> Bool {
        !corrections.hasEdit(for: anchor) && structuredText(at: anchor) == text
    }

    /// Cuts the block at `anchor`, which shows `text`, in two after `offset`
    /// characters of it (the split correction). Returns whether
    /// the block could be split.
    @discardableResult
    public func split(_ anchor: BlockAnchor, at offset: Int, of text: String) -> Bool {
        guard canSplit(anchor, showing: text) else { return false }
        var updated = corrections
        updated.split(anchor, at: offset, of: text)
        guard !updated.applying(to: base).unapplied.contains(.split(anchor, at: offset, of: text)) else {
            return false
        }
        commit(updated)
        return true
    }

    /// Stops flagging `word`, in any case. Does nothing when it is an ignored
    /// word already.
    public func ignoreWord(_ word: String) {
        change { $0.ignoreWord(word) }
    }

    /// Takes back the last change, whether it was made now or before the
    /// project was opened. Returns the corrections that changed by it; none
    /// when there is nothing to take back.
    @discardableResult
    public func undo() -> [Correction] {
        guard canUndo else { return [] }
        let changed = history.undo()
        followHistory()
        return changed
    }

    /// Brings back the change taken back last by ``undo()``. Returns the
    /// corrections that changed by it; none when there is nothing to bring back.
    @discardableResult
    public func redo() -> [Correction] {
        guard canRedo else { return [] }
        let changed = history.redo()
        followHistory()
        return changed
    }

    // MARK: - Questions

    /// The blocks that look like the one at `anchor` and are currently of
    /// type `type`, which the user has not decided about themselves. Used to
    /// offer a correction for them after the user made it for one block.
    public func similarBlocks(like anchor: BlockAnchor, thatAre type: BlockType) -> [BlockAnchor] {
        guard let (_, located) = conversion.locatedBlocks.atPlace(of: anchor) else { return [] }
        return SimilarBlocks.anchors(like: located.source, ofType: type, in: conversion)
            .filter { corrections.type(for: $0) == nil }
    }

    // MARK: - Internals

    /// The text of the block or note at `anchor` before any correction.
    private func automaticText(at anchor: BlockAnchor) -> String? {
        structuredText(at: anchor)
    }

    /// The text of the block at `anchor` after merges and splits but before
    /// edits and types.
    private func structuredText(at anchor: BlockAnchor) -> String? {
        let structured = corrections.structured(from: base)
        return structured.locatedBlocks.atPlace(of: anchor)?.element.block.content.canonicalText
            ?? structured.locatedNotes.atPlace(of: anchor)?.element.note.content.canonicalText
    }

    private func change(_ edit: (inout CorrectionSet) -> Void) {
        var updated = corrections
        edit(&updated)
        commit(updated)
    }

    private func commit(_ updated: CorrectionSet) {
        guard history.record(updated) else { return }
        followHistory()
    }

    /// Brings everything in line with ``history``: every change, undo and redo
    /// included, ends here, so none can forget to save or to tell.
    private func followHistory() {
        recompute()
        persist()
        tellListeners()
    }

    private func recompute() {
        let result = corrections.applying(to: base)
        conversion = result.conversion
        ignored = result.ignored
        unapplied = result.unapplied
    }

    private func persist() {
        guard let location else { return }
        do {
            try storage.save(history, to: location)
            saveError = nil
        } catch {
            saveError = String(describing: error)
        }
    }
}
