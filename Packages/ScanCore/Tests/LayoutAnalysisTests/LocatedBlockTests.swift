import CoreGraphics
import DocumentModel
import Foundation
import LayoutAnalysis
import Testing

private func located(_ text: String, page: Int = 0, _ box: CGRect) -> LocatedBlock {
    LocatedBlock(.paragraph([.text(text)]), source: BlockSource(page: page, box: box))
}

@Suite("Finding a located block by its place")
struct LocatedBlockLookupTests {
    private let blocks = [
        located("one", CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.1)),
        located("two", CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.1)),
        located("three", page: 1, CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.1)),
    ]

    @Test("same place follows the anchor rule: half the union, same page")
    func samePlace() {
        let nudged = BlockAnchor(page: 0, box: CGRect(x: 0.1, y: 0.31, width: 0.8, height: 0.1))
        let found = blocks.atPlace(of: nudged)
        #expect(found?.position == 1)
        #expect(found?.element == blocks[1])
        for anchor in [
            nudged,
            BlockAnchor(page: 1, box: CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.1)),
            BlockAnchor(page: 0, box: CGRect(x: 0.1, y: 0.35, width: 0.8, height: 0.1)),
        ] {
            #expect((blocks.atPlace(of: anchor)?.position) == blocks.firstIndex { anchor.matches($0.source) })
        }
    }

    @Test("starts at finds the block whose first area starts on the same page at the same top")
    func startsAt() {
        // A split shrinks the first part: same top, a smaller box, no longer the same place.
        let shrunk = BlockAnchor(page: 0, box: CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.4))
        #expect(blocks.atPlace(of: shrunk) == nil)
        #expect(blocks.startingAt(shrunk)?.position == 1)
        #expect(blocks.startingAt(BlockAnchor(page: 1, box: shrunk.box)) == nil)
    }

    @Test("covers finds the block that overlaps an area most, counting all its areas on that page")
    func covers() {
        var merged = blocks
        merged[0].source.continuations.append(PageArea(page: 0, box: CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.1)))
        let area = PageArea(page: 0, box: CGRect(x: 0.1, y: 0.52, width: 0.8, height: 0.1))
        #expect(merged.covering(area)?.position == 0)
        #expect(blocks.covering(area) == nil)
        #expect(blocks.covering(PageArea(page: 2, box: area.box)) == nil)
    }

    @Test("a block anchor encodes as before: page and box")
    func anchorJSON() throws {
        let anchor = BlockAnchor(page: 3, box: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.125))
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(anchor)) as? [String: Any]
        #expect(Set(json?.keys.map(\.self) ?? []) == ["page", "box"])
        #expect(try JSONDecoder().decode(BlockAnchor.self, from: JSONEncoder().encode(anchor)) == anchor)
    }
}
