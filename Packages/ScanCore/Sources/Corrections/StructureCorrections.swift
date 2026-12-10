import Conversion
import CoreGraphics
import DocumentModel
import LayoutAnalysis

public extension CorrectionSet {
    /// Records that the block at `first` takes in the block that follows it,
    /// at `second`.
    ///
    /// `texts` are the canonical texts of the two blocks as the pipeline
    /// produced them (after earlier merges and splits). Edits made to either
    /// block are carried over as one edit of the merged block, so nothing the
    /// user fixed is lost; the type of `second` is dropped, because the merged
    /// block has the type of `first`.
    mutating func merge(_ first: BlockAnchor, with second: BlockAnchor, texts: (first: String, second: String)) {
        let firstEdit = removeEdit(at: first)
        let secondEdit = removeEdit(at: second)
        resetType(for: second)
        corrections.append(.merge(first, with: second))
        guard firstEdit != nil || secondEdit != nil else { return }
        let head = firstEdit ?? (texts.first, texts.first)
        let tail = secondEdit ?? (texts.second, texts.second)
        corrections.append(.edit(first, from: head.from + " " + tail.from, to: head.to + " " + tail.to))
    }

    /// Records that the block at `anchor`, whose text as the pipeline
    /// produced it is `text`, is cut after `offset` characters of that text.
    ///
    /// The type and the edit the block had are dropped: they described the
    /// block as a whole, and the user's `offset` is a position in its
    /// recognized text.
    mutating func split(_ anchor: BlockAnchor, at offset: Int, of text: String) {
        resetType(for: anchor)
        _ = removeEdit(at: anchor)
        corrections.append(.split(anchor, at: offset, of: text))
    }

    /// The conversion with only the merges and splits applied: the blocks as
    /// edits and types see them. Text that is edited later is compared
    /// against the text of these blocks.
    func structured(from conversion: Conversion) -> Conversion {
        structure(of: conversion).conversion
    }
}

extension CorrectionSet {
    private mutating func removeEdit(at anchor: BlockAnchor) -> (from: String, to: String)? {
        var removed: (from: String, to: String)?
        corrections.removeAll { correction in
            guard case let .edit(other, from, to) = correction, other.matches(anchor) else { return false }
            removed = removed ?? (from, to)
            return true
        }
        return removed
    }

    /// Splits the note text at `anchor`: the first part stays the note, the
    /// rest is not a note and goes among the blocks, where its place on the
    /// page puts it. Neither part has a block style. Returns whether there
    /// was a note to split.
    private func splitNote(
        at anchor: BlockAnchor, offset: Int, of text: String,
        notes: inout [LocatedNote], blocks: inout [LocatedBlock]
    ) -> Bool {
        guard let (index, located) = notes.atPlace(of: anchor), located.note.content.canonicalText == text,
              let parts = located.note.content.splitting(atCanonicalOffset: offset) else { return false }
        let places = located.source.split(afterCharacters: offset, of: text.count)
        var note = located.note
        note.content = parts.first
        notes[index] = LocatedNote(note, source: places.first)
        let position = blocks.firstIndex { places.second.isBefore($0.source) } ?? blocks.count
        blocks.insert(LocatedBlock(.paragraph(parts.second), source: places.second), at: position)
        return true
    }

    /// Applies the merges and splits in order, giving the conversion and the
    /// numbers of the corrections that found their blocks. A block a merge or
    /// split made has no block style: recognition never saw it.
    func structure(of conversion: Conversion) -> (conversion: Conversion, applied: Set<Int>) {
        var blocks = conversion.locatedBlocks
        var notes = conversion.locatedNotes
        var applied = Set<Int>()
        for (number, correction) in corrections.enumerated() {
            switch correction {
            case let .merge(first, second):
                guard let (index, head) = blocks.atPlace(of: first), index + 1 < blocks.count,
                      second.matches(blocks[index + 1].source),
                      let merged = head.merged(with: blocks[index + 1]) else { continue }
                blocks.replaceSubrange(index ... index + 1, with: [merged])
                applied.insert(number)
            case let .split(anchor, offset, text):
                if let (index, block) = blocks.atPlace(of: anchor) {
                    guard let parts = block.split(afterCharacters: offset, of: text) else { continue }
                    blocks.replaceSubrange(index ... index, with: [parts.first, parts.second])
                    applied.insert(number)
                } else if splitNote(at: anchor, offset: offset, of: text, notes: &notes, blocks: &blocks) {
                    applied.insert(number)
                }
            default:
                continue
            }
        }
        var result = conversion
        result.locatedBlocks = blocks
        result.locatedNotes = notes
        return (result, applied)
    }
}

private extension LocatedBlock {
    /// This block with the text of `next` after it, lying where both did;
    /// `nil` when either is a figure.
    func merged(with next: LocatedBlock) -> LocatedBlock? {
        guard let content = block.splittableContent, let more = next.block.splittableContent else { return nil }
        var merged = source
        merged.continuations += next.source.areas
        return LocatedBlock(block.replacingContent(content.joined(with: more)), source: merged)
    }

    /// This block cut in two after `offset` characters of `text`, which must
    /// be its canonical text; `nil` for a figure or a text that changed.
    func split(afterCharacters offset: Int, of text: String) -> (first: LocatedBlock, second: LocatedBlock)? {
        guard let content = block.splittableContent, content.canonicalText == text,
              let parts = content.splitting(atCanonicalOffset: offset) else { return nil }
        let places = source.split(afterCharacters: offset, of: text.count)
        return (
            LocatedBlock(block.replacingContent(parts.first), source: places.first),
            LocatedBlock(block.replacingContent(parts.second), source: places.second)
        )
    }
}

private extension Block {
    /// The text of a heading or paragraph; `nil` for a figure.
    var splittableContent: [Inline]? {
        if case .figure = self {
            nil
        } else {
            content
        }
    }
}

extension BlockSource {
    /// Whether this source starts before `other` in reading order.
    func isBefore(_ other: BlockSource) -> Bool {
        (page, box.minY) < (other.page, other.box.minY)
    }
}
