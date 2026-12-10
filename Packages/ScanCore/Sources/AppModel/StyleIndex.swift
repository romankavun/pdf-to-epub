import Conversion
import LayoutAnalysis
import Styles
import TextReview

/// A document's styles, grouped once when the review opens, with what it
/// takes to find the style of a block.
struct StyleIndex {
    /// `nil` for a project without styles.
    let styles: [Styles.Style]?
    let sections: [ReviewModel.StyleSection]
    /// The style of each block, note text and line of page furniture, by its
    /// index in ``styles``.
    let memberStyle: [StyleMember: Int]
    /// The recognized blocks that start on each page, with their index.
    let blocksByPage: [Int: [IndexedBlock]]
    /// The warnings of the styles that are probably wrong, by style.
    let warnings: [Styles.Style.ID: StyleWarning]

    init(base: Conversion, detector: SuspiciousWordDetector) {
        let grouped = StyleGrouping.styles(
            blocks: base.locatedBlocks, notes: base.locatedNotes, pageFurniture: base.pageFurniture
        )
        let styles = grouped.isEmpty ? nil : grouped
        self.styles = styles
        sections = Dictionary(grouping: styles ?? [], by: \.type)
            .map {
                ReviewModel.StyleSection(type: $0.key, styles: $0.value.sorted { $0.paletteIndex < $1.paletteIndex })
            }
            .sorted { $0.type < $1.type }
        memberStyle = Dictionary(
            (styles ?? []).enumerated().flatMap { index, style in style.members.map { ($0, index) } }
        ) { first, _ in first }
        blocksByPage = Dictionary(
            grouping: base.locatedBlocks.enumerated().map { IndexedBlock(index: $0.offset, source: $0.element.source) },
            by: \.source.page
        )
        if let styles {
            let document = base.document
            let misrecognized = Self.misrecognized(in: styles, document: document, detector: detector)
            warnings = Dictionary(uniqueKeysWithValues: styles.compactMap { style in
                StyleWarning(
                    for: style, pageFurniture: base.pageFurniture, blocks: document.blocks, misrecognized: misrecognized
                ).map { (style.id, $0) }
            })
        } else {
            warnings = [:]
        }
    }
}

/// A recognized block's place with its index among the located blocks, so
/// the blocks of one page can be searched by place and still name the block.
struct IndexedBlock: Located {
    let index: Int
    let source: BlockSource
}
