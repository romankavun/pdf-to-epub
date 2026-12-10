import Conversion
import CoreGraphics
import DocumentModel
import Foundation
import LayoutAnalysis

public extension Conversion {
    /// The blocks and notes of `document` as a conversion, each given a
    /// made-up block source: page 0, one line per block, the note texts
    /// after the blocks. None has a block style. For tests that need blocks
    /// but not their places; a block never exists without its block source
    /// (ADR 0012).
    ///
    /// The conversion's chapters are cut from the blocks again
    /// (``DocumentModel/Chapter/chapters(from:fallbackTitle:)``).
    init(
        madeUpSourcesFor document: Document, pageURLs: [URL] = [], unlinkedReferences: Int = 0,
        unlinkedNotes: Int = 0
    ) {
        let blocks = document.blocks
        self.init(
            metadata: document.metadata,
            locatedBlocks: blocks.enumerated()
                .map { LocatedBlock($0.element, source: Self.madeUpSource(line: $0.offset)) },
            locatedNotes: document.notes.enumerated().map {
                LocatedNote($0.element, source: Self.madeUpSource(line: blocks.count + $0.offset))
            },
            images: document.images,
            coverImageID: document.coverImageID,
            pageURLs: pageURLs,
            unlinkedReferences: unlinkedReferences,
            unlinkedNotes: unlinkedNotes
        )
    }

    /// The blocks and notes of `document` as a conversion, placed at the
    /// given block sources in order: `blockSources[i]` is the place of the
    /// document's block `i`, `noteSources[i]` that of note `i`. None has a
    /// block style. For tests that place blocks by hand.
    init(
        placing document: Document,
        pageURLs: [URL] = [],
        blockSources: [BlockSource],
        noteSources: [BlockSource] = []
    ) {
        precondition(blockSources.count == document.blocks.count && noteSources.count == document.notes.count)
        self.init(
            metadata: document.metadata,
            locatedBlocks: zip(document.blocks, blockSources).map { LocatedBlock($0, source: $1) },
            locatedNotes: zip(document.notes, noteSources).map { LocatedNote($0, source: $1) },
            images: document.images,
            coverImageID: document.coverImageID,
            pageURLs: pageURLs
        )
    }

    /// The made-up block source of the block on line `line` of page 0.
    static func madeUpSource(line: Int) -> BlockSource {
        BlockSource(page: 0, box: CGRect(x: 0.1, y: 0.02 * Double(line), width: 0.8, height: 0.015))
    }
}
