import Conversion
import DocumentModel
import Foundation
import LayoutAnalysis

/// The structure of a converted document, reduced to what a golden file asserts:
/// block kinds, heading levels, deciding rules, text and which notes each
/// block refers to.
///
/// Ids and image bytes are left out because they carry no layout meaning and
/// would make every file noisy.
public struct DocumentSnapshot: Codable, Equatable, Sendable {
    public struct BlockEntry: Codable, Equatable, Sendable {
        /// `heading`, `paragraph` or `figure`.
        public var kind: String
        /// Heading level; absent for other kinds.
        public var level: Int?
        /// The text without formatting; a figure's caption.
        public var text: String
        /// Labels of the notes the block refers to, in order.
        public var notes: [String]?
        /// The deciding rule (``DecidingRule``'s raw value); absent when the
        /// conversion kept no styles.
        public var rule: String?
    }

    public struct NoteEntry: Codable, Equatable, Sendable {
        public var label: String
        public var text: String
        /// The deciding rule of the note text, as for a block.
        public var rule: String?
    }

    public var blocks: [BlockEntry]
    public var notes: [NoteEntry]
    public var unlinkedReferences: Int
    public var unlinkedNotes: Int
    /// `true` when the document has a cover image; absent otherwise.
    public var hasCover: Bool?

    /// The snapshot of `conversion`, with the deciding rule of every block
    /// and note that has a block style.
    public init(_ conversion: Conversion) {
        self.init(
            document: conversion.document, unlinkedReferences: conversion.unlinkedReferences,
            unlinkedNotes: conversion.unlinkedNotes, blockStyles: conversion.locatedBlocks.map(\.style),
            noteStyles: conversion.locatedNotes.map(\.style)
        )
    }

    /// - Parameters:
    ///   - blockStyles: The block style of each block, whose deciding rule the
    ///     snapshot records; none for a block without one.
    ///   - noteStyles: The block style of each note text, likewise.
    public init(
        document: Document, unlinkedReferences: Int, unlinkedNotes: Int,
        blockStyles: [BlockStyle?] = [], noteStyles: [BlockStyle?] = []
    ) {
        let labels = Dictionary(uniqueKeysWithValues: document.notes.map { ($0.id, $0.label) })
        blocks = document.chapters.flatMap(\.blocks).map { block in
            let references = block.referencedNoteIDs.map { labels[$0] ?? "?" }
            let notes = references.isEmpty ? nil : references
            switch block {
            case let .heading(level, content): return BlockEntry(
                    kind: "heading",
                    level: level,
                    text: content.plainText,
                    notes: notes
                )
            case let .paragraph(content): return BlockEntry(kind: "paragraph", text: content.plainText, notes: notes)
            case let .figure(figure): return BlockEntry(kind: "figure", text: figure.caption.plainText, notes: notes)
            }
        }
        for index in blocks.indices where blockStyles.indices.contains(index) {
            blocks[index].rule = blockStyles[index]?.rule.rawValue
        }
        notes = document.notes.enumerated().map { index, note in
            let rule = noteStyles.indices.contains(index) ? noteStyles[index]?.rule.rawValue : nil
            return NoteEntry(label: note.label, text: note.content.plainText, rule: rule)
        }
        self.unlinkedReferences = unlinkedReferences
        self.unlinkedNotes = unlinkedNotes
        hasCover = document.coverImageID == nil ? nil : true
    }

    /// Differences from `expected`, one sentence each; empty when this
    /// snapshot matches. Kinds, levels, note links and counts must be equal;
    /// text only has to be `textThreshold` alike (see ``TextSimilarity``).
    public func differences(from expected: DocumentSnapshot, textThreshold: Double = 0.8) -> [String] {
        var found: [String] = []
        if blocks.count != expected.blocks.count {
            found.append("block count \(blocks.count), expected \(expected.blocks.count)")
        }
        for (index, pair) in zip(blocks, expected.blocks).enumerated() {
            found += Self.differences(of: pair.0, from: pair.1, index: index, threshold: textThreshold)
        }
        if notes.count != expected.notes.count {
            found.append("note count \(notes.count), expected \(expected.notes.count)")
        }
        for (index, pair) in zip(notes, expected.notes).enumerated() {
            let (actual, wanted) = pair
            if actual.label != wanted.label {
                found.append("note \(index): label \(actual.label), expected \(wanted.label)")
            }
            if let rule = wanted.rule, actual.rule != rule {
                found.append("note \(index): rule \(actual.rule ?? "none"), expected \(rule)")
            }
            if !TextSimilarity.matches(actual.text, wanted.text, threshold: textThreshold) {
                found.append("note \(index): text \"\(actual.text)\", expected \"\(wanted.text)\"")
            }
        }
        if unlinkedReferences != expected.unlinkedReferences {
            found.append("unlinked references \(unlinkedReferences), expected \(expected.unlinkedReferences)")
        }
        if (hasCover ?? false) != (expected.hasCover ?? false) {
            found.append("cover \(hasCover ?? false), expected \(expected.hasCover ?? false)")
        }
        if unlinkedNotes != expected.unlinkedNotes {
            found.append("unlinked notes \(unlinkedNotes), expected \(expected.unlinkedNotes)")
        }
        return found
    }

    private static func differences(of actual: BlockEntry, from wanted: BlockEntry, index: Int,
                                    threshold: Double) -> [String]
    {
        var found: [String] = []
        if actual.kind != wanted.kind || actual.level != wanted.level {
            found
                .append(
                    "block \(index): \(actual.kind) \(actual.level ?? 0), expected \(wanted.kind) \(wanted.level ?? 0)"
                )
        }
        if let rule = wanted.rule, actual.rule != rule {
            found.append("block \(index): rule \(actual.rule ?? "none"), expected \(rule)")
        }
        if (actual.notes ?? []) != (wanted.notes ?? []) {
            found.append("block \(index): note references \(actual.notes ?? []), expected \(wanted.notes ?? [])")
        }
        if !TextSimilarity.matches(actual.text, wanted.text, threshold: threshold) {
            found.append("block \(index): text \"\(actual.text)\", expected \"\(wanted.text)\"")
        }
        return found
    }
}

/// Reads and writes the expected snapshots under `Tests/Fixtures/golden/`.
public enum GoldenStore {
    /// Set to `1` to rewrite expectation files from the actual result
    /// instead of comparing; review the diff before committing.
    public static let recordVariable = "GOLDEN_RECORD"

    public static var isRecording: Bool {
        ProcessInfo.processInfo.environment[recordVariable] == "1"
    }

    /// The fixtures folder of this package, found from this file's location.
    public static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/golden", isDirectory: true)

    public static func url(for name: String) -> URL {
        directory.appendingPathComponent(name + ".json")
    }

    public static func load(_ name: String) throws -> DocumentSnapshot {
        try JSONDecoder().decode(DocumentSnapshot.self, from: Data(contentsOf: url(for: name)))
    }

    public static func save(_ snapshot: DocumentSnapshot, as name: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoder.encode(snapshot).write(to: url(for: name))
    }
}
