import Conversion
import Corrections
import LayoutAnalysis

/// Undo and redo, which go to the block that changed: the step may have been
/// made long ago, on a page far from the one being viewed.
public extension ReviewModel {
    /// Whether a correction can be taken back.
    var canUndo: Bool {
        project.canUndo
    }

    /// Takes back the last correction and goes to the block it was about.
    func undo() {
        guard project.canUndo else { return }
        goToBlocks(of: changeProject { $0.undo() })
    }

    /// Whether an undone correction can be applied again.
    var canRedo: Bool {
        project.canRedo
    }

    /// Brings back the correction taken back last by ``undo()`` and goes to
    /// the block it is about.
    func redo() {
        guard project.canRedo else { return }
        goToBlocks(of: changeProject { $0.redo() })
    }
}

private extension ReviewModel {
    /// Selects a block that `corrections` name: one that starts on the page
    /// being viewed, the selected one if it does, else the first in the
    /// document. The page and the selection stay when the corrections are about
    /// the whole document, when no block is found, and while a style's blocks
    /// replace the block list.
    func goToBlocks(of corrections: [Correction]) {
        guard !isShowingStyle else { return }
        let changed = Set(corrections.flatMap(itemIDs(of:)))
        let items = pages.flatMap(\.items).filter { changed.contains($0.id) }
        let here = items.filter { $0.anchor.page == pageIndex }
        if let target = here.first(where: { $0.id == selectedItemID }) ?? here.first ?? items.first {
            select(itemID: target.id)
        }
    }

    /// The items that the blocks and note texts named by `correction` are now,
    /// whether it was just applied or taken back: that of a block a merge took
    /// in is the merged block, and that of a split block its first part.
    func itemIDs(of correction: Correction) -> [ItemID] {
        let (blocks, notes) = (project.conversion.locatedBlocks, project.conversion.locatedNotes)
        let found: [ItemID?] = switch correction {
        case let .retype(anchor, _), let .edit(anchor, _, _):
            [
                blocks.atPlace(of: anchor).map { .block($0.position) }
                    ?? project.ignored.atPlace(of: anchor).map { .ignored($0.position) }
                    ?? notes.atPlace(of: anchor).map { .note($0.element.note.id) },
            ]
        case let .merge(first, second):
            [first, second].map { block(at: PageArea(page: $0.page, box: $0.box)) }
        case let .split(anchor, _, _):
            // Not by the same place: that may be the second part, when it is
            // most of what the whole block was.
            [
                blocks.startingAt(anchor).map { .block($0.position) }
                    ?? notes.startingAt(anchor).map { .note($0.element.note.id) },
            ]
        case .replaceWord, .ignoreWord: []
        }
        return found.compactMap(\.self)
    }
}
