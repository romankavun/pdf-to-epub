import Conversion
import DocumentModel

/// What looks wrong in a document: its suspicious words, without the ones the
/// person chose to ignore, and the pages that may have lost their text. The
/// review, the summary and `pagescan` all read it, so they cannot disagree.
///
/// Making a report is cheap; only the questions about words read text, and
/// ``suspiciousWords`` reads the whole document, so ask it off the main
/// thread for a long one. Nothing is cached.
public struct QualityReport: Sendable {
    /// Why a word was flagged.
    public enum Reason: Sendable, Equatable {
        /// Latin and Cyrillic letters in one word: a look-alike letter from
        /// the wrong alphabet ("Журавeль" with a Latin "e").
        case mixedScript
        /// A digit with letters on both sides: a letter read as a digit
        /// ("сл0во").
        case digitInsideWord

        /// The correction to offer for `word`, flagged for this reason: the
        /// look-alike character swapped for the one the rest of the word uses;
        /// `nil` when no look-alike is known.
        public func suggestion(for word: String) -> String? {
            SuspiciousWordDetector().suggestion(for: word, reason: self)
        }
    }

    /// A piece of a block's or note's text: one suspicious word, the text
    /// between two of them, or a note reference.
    public struct Segment: Sendable, Equatable {
        /// The piece, with the emphasis of the text it was cut from.
        public var inline: Inline
        /// Why the piece, a single word, looks misread; `nil` for the rest,
        /// ignored words included.
        public var reason: Reason?

        public init(_ inline: Inline, reason: Reason? = nil) {
            self.inline = inline
            self.reason = reason
        }
    }

    private let conversion: Conversion
    private let ignoredWords: Set<String>
    private let lostText: Set<Int>

    /// Reports on `conversion`, as it is after any corrections.
    ///
    /// - Parameter ignoredWords: The ignored words, lowercased; empty for a
    ///   conversion nobody has reviewed. Not defaulted, so that a caller with
    ///   a project does not forget them.
    public init(of conversion: Conversion, ignoring ignoredWords: Set<String>) {
        self.conversion = conversion
        self.ignoredWords = ignoredWords
        lostText = LostText.figures(in: conversion)
    }

    /// The text of the block at `index` in
    /// ``Conversion/Conversion/locatedBlocks`` (for a figure, its caption),
    /// every suspicious word a segment of its own.
    public func segments(ofBlockAt index: Int) -> [Segment] {
        segments(of: conversion.locatedBlocks[index].block.content)
    }

    /// The text of the note at `index` in
    /// ``Conversion/Conversion/locatedNotes``, split like a block's.
    public func segments(ofNoteAt index: Int) -> [Segment] {
        segments(of: conversion.locatedNotes[index].note.content)
    }

    /// Whether the block at `index` in ``Conversion/Conversion/locatedBlocks``
    /// is a figure that is all there is on its page, over the text area and
    /// without a caption: the page's text was probably taken for a picture and
    /// never read.
    public func mayHideText(blockAt index: Int) -> Bool {
        lostText.contains(index)
    }

    /// The number of suspicious words in the blocks, captions and note texts.
    public var suspiciousWords: Int {
        let contents = conversion.locatedBlocks.map(\.block.content) + conversion.locatedNotes.map(\.note.content)
        return contents.reduce(0) { $0 + segments(of: $1).count { $0.reason != nil } }
    }

    /// The number of pages with a figure that ``mayHideText(blockAt:)``; such
    /// a figure is alone on its page.
    public var pagesThatMayHaveLostText: Int {
        lostText.count
    }

    private func segments(of content: [Inline]) -> [Segment] {
        content.flatMap { inline -> [Segment] in
            switch inline {
            case let .text(text): segments(of: text, as: Inline.text)
            case let .emphasis(text): segments(of: text, as: Inline.emphasis)
            case let .strong(text): segments(of: text, as: Inline.strong)
            case .noteReference: [Segment(inline)]
            }
        }
    }

    private func segments(of text: String, as inline: (String) -> Inline) -> [Segment] {
        SuspiciousWordDetector().segments(of: text, ignoring: ignoredWords)
            .map { Segment(inline($0.text), reason: $0.reason) }
    }
}
