import LayoutAnalysis

/// What a block is, as the user decided it.
public enum BlockType: Sendable, Codable, Hashable {
    case paragraph
    /// `level` 1 is a chapter title; the exporter nests deeper levels.
    case heading(level: Int)
    /// Not part of the document: a page decoration, a stray scan.
    case ignored
}

/// One decision of the user. Corrections are kept apart from the output of
/// OCR and layout analysis and applied on top of it, so converting the document
/// again does not lose them.
public enum Correction: Sendable, Codable, Equatable {
    /// The block at the anchor is of the given type.
    case retype(BlockAnchor, to: BlockType)
    /// The text of the block or note at the anchor, whose automatic text
    /// was `from`, is `to`. Both are in the canonical form of
    /// ``Swift/Array/canonicalText``. If the automatic text has changed, the
    /// edit is stale and not applied.
    case edit(BlockAnchor, from: String, to: String)
    /// Every whole word `word` in the document's text is `replacement`.
    case replaceWord(String, with: String)
    /// The block at the first anchor takes in the block that follows it, at
    /// the second anchor: one block with the text of both, joined by a space,
    /// and the type of the first. The two are neighbours in the document as it
    /// stands after the corrections before this one.
    case merge(BlockAnchor, with: BlockAnchor)
    /// The block at the anchor, whose text was `of` (canonical form), is cut
    /// in two after `offset` characters of that text. The spaces around the
    /// cut are dropped. If the text has changed since, the split is stale and
    /// not applied. The second part lies where the text says it does: see
    /// ``Swift/Array/splitting(atCanonicalOffset:)``.
    case split(BlockAnchor, at: Int, of: String)
    /// The word, lowercased, is an ignored word: it is not flagged as
    /// suspicious in any case, anywhere in the document. No text changes, so
    /// there is nothing it could fail to apply to (ADR 0014).
    case ignoreWord(String)
}
