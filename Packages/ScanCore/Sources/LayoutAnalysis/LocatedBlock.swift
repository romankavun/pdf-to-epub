import CoreGraphics
import DocumentModel

/// A block together with its block source and, as recognition produced it,
/// its block style (see GLOSSARY.md, *Located block*).
///
/// A block is never made without its block source, so lists of blocks and
/// of their places cannot drift apart (ADR 0012).
public struct LocatedBlock: Sendable, Equatable, Codable, Located {
    public var block: Block
    /// Where the block lies in the scans.
    public var source: BlockSource
    /// How the block looked and why it got its type; `nil` for a block a
    /// merge or split made, which recognition never saw.
    public var style: BlockStyle?

    public init(_ block: Block, source: BlockSource, style: BlockStyle? = nil) {
        self.block = block
        self.source = source
        self.style = style
    }
}

/// A note together with the block source of its note text and, as
/// recognition produced it, its block style (see GLOSSARY.md, *Located note*).
public struct LocatedNote: Sendable, Equatable, Codable, Located {
    public var note: Note
    /// Where the note text lies in the scans.
    public var source: BlockSource
    /// How the note text looked; `nil` when recognition did not measure it.
    public var style: BlockStyle?

    public init(_ note: Note, source: BlockSource, style: BlockStyle? = nil) {
        self.note = note
        self.source = source
        self.style = style
    }
}

/// Something with a block source: a located block or a located note. The
/// lookups by place are written once, for both.
public protocol Located {
    /// Where it lies in the scans.
    var source: BlockSource { get }
}

public extension Array where Element: Located {
    /// The first element at the same place as `anchor`, by the anchor's
    /// rule (``BlockAnchor/matches(_:)-(BlockAnchor)``): how a correction
    /// finds its block.
    func atPlace(of anchor: BlockAnchor) -> (position: Int, element: Element)? {
        found { anchor.matches($0.source) }
    }

    /// The first element whose block source starts on the page of `anchor`
    /// at the top of its box. A split leaves the first part starting where
    /// the whole block did, with a smaller box that is no longer the same
    /// place.
    func startingAt(_ anchor: BlockAnchor) -> (position: Int, element: Element)? {
        found { $0.source.page == anchor.page && abs($0.source.box.minY - anchor.box.minY) < Self.sameTop }
    }

    /// The element whose areas on the page of `area` overlap it most; `nil`
    /// when none overlaps it at all. A block that a merge took in is found
    /// in the block that took it, whose areas now cover it.
    func covering(_ area: PageArea) -> (position: Int, element: Element)? {
        var best: (position: Int, overlap: CGFloat)?
        for (position, element) in enumerated() {
            let boxes = element.source.areas.filter { $0.page == area.page }.map(\.box)
            guard let first = boxes.first else { continue }
            let common = boxes.dropFirst().reduce(first) { $0.union($1) }.intersection(area.box)
            let overlap = common.isNull ? 0 : common.width * common.height
            if overlap > 0, overlap > best?.overlap ?? 0 {
                best = (position, overlap)
            }
        }
        return best.map { ($0.position, self[$0.position]) }
    }

    /// Two tops closer than this are the same, allowing for rounding.
    private static var sameTop: CGFloat {
        0.0001
    }

    private func found(where isMatch: (Element) -> Bool) -> (position: Int, element: Element)? {
        firstIndex(where: isMatch).map { ($0, self[$0]) }
    }
}
