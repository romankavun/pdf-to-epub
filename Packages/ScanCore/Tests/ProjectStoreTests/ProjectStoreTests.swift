import Conversion
import CoreGraphics
import Corrections
import DocumentModel
import Foundation
import LayoutAnalysis
import ProjectStore
import Testing

private func sampleConversion(imageBytes: [UInt8] = [1, 2, 3], title: String = "T") -> Conversion {
    let blocks: [Block] = [
        .heading(level: 1, content: ["One"]),
        .paragraph(["Text", .noteReference("note-1"), .emphasis(" more")]),
        .figure(Figure(imageID: "figure-001", alternativeText: "", caption: ["Fig."])),
    ]
    let styles = [
        BlockStyle(rule: .largerThanText, lineHeight: 1.8, ink: 1.1, alignment: .centered, width: 0.4),
        BlockStyle(rule: .paragraph, alignment: .indented, lineCount: 4, spaceAbove: 2.5, spaceBelow: 1),
        nil,
    ]
    return Conversion(
        metadata: DocumentMetadata(identifier: "urn:test", title: title, author: "A", language: "uk"),
        locatedBlocks: blocks.indices.map { index in
            LocatedBlock(
                blocks[index],
                source: BlockSource(page: 0, box: CGRect(x: 0.1, y: 0.2 * Double(index), width: 0.8, height: 0.1)),
                style: styles[index]
            )
        },
        locatedNotes: [LocatedNote(
            Note(id: "note-1", label: "1", content: ["Note."]),
            source: BlockSource(page: 1, box: CGRect(x: 0.1, y: 0.8, width: 0.8, height: 0.1)),
            style: BlockStyle(rule: .noteText, lineHeight: 0.8, zone: .bottom, opensWithNoteLabel: true)
        )],
        pageFurniture: [PageFurniture(
            area: PageArea(page: 1, box: CGRect(x: 0.45, y: 0.95, width: 0.1, height: 0.02)), text: "12",
            style: BlockStyle(rule: .pageNumber, width: 0.1, zone: .bottom)
        )],
        images: [ImageResource(
            id: "figure-001",
            filename: "figure-001.png",
            mediaType: "image/png",
            data: Data(imageBytes)
        )],
        coverImageID: "figure-001",
        pageURLs: [URL(fileURLWithPath: "/scans/1.png"), URL(fileURLWithPath: "/scans/2.png")],
        unlinkedReferences: 2,
        unlinkedNotes: 1
    )
}

private func sampleCorrections() -> CorrectionSet {
    var set = CorrectionSet()
    set.setType(.heading(level: 2), for: BlockAnchor(page: 0, box: CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.1)))
    set.replaceWord("a", with: "b")
    set.merge(
        BlockAnchor(page: 0, box: CGRect(x: 0.1, y: 0.4, width: 0.8, height: 0.1)),
        with: BlockAnchor(page: 1, box: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.1)),
        texts: ("", "")
    )
    set.split(BlockAnchor(page: 1, box: CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.1)), at: 4, of: "One two three.")
    return set
}

/// Each test gets an empty folder to put the project in, removed afterwards.
private func withFolder<T>(_ body: (URL) throws -> T) throws -> T {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try body(folder)
}

@Suite("ProjectStore")
struct ProjectStoreTests {
    private let store = ProjectStore()

    @Test("a created project loads back with the same conversion and no corrections")
    func roundTrip() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            let conversion = sampleConversion()
            try store.create(conversion, at: url)
            let project = try store.load(from: url)
            #expect(project.conversion == conversion)
            #expect(project.corrections.isEmpty)
            #expect(store.isProject(at: url))
        }
    }

    @Test("images are files in the bundle, not part of the JSON")
    func imagesAreFiles() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            try store.create(sampleConversion(imageBytes: [9, 8, 7]), at: url)
            #expect(try Data(contentsOf: url.appendingPathComponent("images/figure-001.png")) == Data([9, 8, 7]))
            let json = try String(contentsOf: url.appendingPathComponent("project.json"), encoding: .utf8)
            #expect(!json.contains("CQgH")) // base64 of 9, 8, 7
        }
    }

    @Test("saved corrections, merges and splits come back with the project")
    func savesCorrections() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            try store.create(sampleConversion(), at: url)
            try store.save(CorrectionHistory(sampleCorrections()), to: url)
            #expect(try store.load(from: url).corrections == sampleCorrections())
        }
    }

    @Test("ignored words come back with the corrections and have no file of their own")
    func savesIgnoredWords() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            try store.create(sampleConversion(), at: url)
            var corrections = sampleCorrections()
            corrections.ignoreWord("бо")
            try store.save(CorrectionHistory(corrections), to: url)
            #expect(try store.load(from: url).corrections.ignoredWords == ["бо"])
            let files = try FileManager.default.contentsOfDirectory(atPath: url.path)
            #expect(Set(files) == ["project.json", "corrections.json", "images"])
        }
    }

    /// Writes a project whose last of three changes was undone.
    private func saveHistory(to url: URL) throws -> CorrectionHistory {
        try store.create(sampleConversion(), at: url)
        var corrections = sampleCorrections()
        var history = CorrectionHistory(corrections)
        corrections.ignoreWord("бо")
        history.record(corrections)
        corrections.replaceWord("a", with: "c")
        history.record(corrections)
        history.undo()
        try store.save(history, to: url)
        return history
    }

    @Test("what can be undone and redone comes back with the corrections, from the same file")
    func savesHistory() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            let history = try saveHistory(to: url)
            let loaded = try store.load(from: url)
            #expect(loaded.history == history)
            #expect(loaded.history.canUndo && loaded.history.canRedo)
            #expect(loaded.corrections == history.current)
            let files = try FileManager.default.contentsOfDirectory(atPath: url.path)
            #expect(Set(files) == ["project.json", "corrections.json", "images"])
        }
    }

    @Test("a project whose history does not fit its corrections opens with the corrections and no history")
    func historyThatDoesNotFit() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            let history = try saveHistory(to: url)
            // The last correction, which the last step added, taken out by hand.
            let file = url.appendingPathComponent("corrections.json")
            var json = try #require(
                JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
            )
            var stored = try #require(json["history"] as? [String: Any])
            var corrections = try #require(stored["corrections"] as? [Any])
            corrections.removeLast()
            stored["corrections"] = corrections
            json["history"] = stored
            try JSONSerialization.data(withJSONObject: json).write(to: file)

            let loaded = try store.load(from: url)
            #expect(loaded.corrections.corrections == history.current.corrections.dropLast())
            #expect(!loaded.history.canUndo && !loaded.history.canRedo)
        }
    }

    @Test("creating over an existing item fails and leaves it alone")
    func refusesToOverwrite() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            try Data("keep".utf8).write(to: url.appendingPathComponent("note.txt"))
            #expect(throws: ProjectStoreError.alreadyExists) { try store.create(sampleConversion(), at: url) }
            #expect(FileManager.default.fileExists(atPath: url.appendingPathComponent("note.txt").path))
        }
    }

    @Test("a folder without a project file is not a project")
    func notAProject() throws {
        try withFolder { folder in
            #expect(!store.isProject(at: folder))
            #expect(throws: ProjectStoreError.notAProject) { try store.load(from: folder) }
        }
    }

    @Test("a project from a newer format is refused")
    func newerFormat() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            try store.create(sampleConversion(), at: url)
            let file = url.appendingPathComponent("project.json")
            let json = try String(contentsOf: file, encoding: .utf8)
                .replacingOccurrences(of: "\"formatVersion\" : 5", with: "\"formatVersion\" : 99")
            try Data(json.utf8).write(to: file)
            #expect(throws: ProjectStoreError.unsupportedVersion(99)) { try store.load(from: url) }
        }
    }

    @Test("located blocks and notes come back with their sources, block styles and page furniture")
    func locatedRoundTrip() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            let conversion = sampleConversion()
            try store.create(conversion, at: url)
            let loaded = try store.load(from: url).conversion
            #expect(loaded.locatedBlocks == conversion.locatedBlocks)
            #expect(loaded.locatedNotes == conversion.locatedNotes)
            #expect(loaded.pageFurniture == conversion.pageFurniture)
            let json = try String(contentsOf: url.appendingPathComponent("project.json"), encoding: .utf8)
            #expect(json.contains("\"formatVersion\" : 5"))
        }
    }

    @Test("a project of an earlier format is refused as unsupported", arguments: [1, 2, 3, 4])
    func olderFormat(version: Int) throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            try store.create(sampleConversion(), at: url)
            let file = url.appendingPathComponent("project.json")
            // The shape of format 2: a document's chapters and parallel lists.
            let json: [String: Any] = [
                "formatVersion": version, "chapters": [], "notes": [], "images": [], "pageURLs": [],
                "blockSources": [], "noteSources": [], "unlinkedReferences": 0, "unlinkedNotes": 0,
                "metadata": ["identifier": "urn:test", "title": "T", "language": "uk"],
            ]
            try JSONSerialization.data(withJSONObject: json).write(to: file)
            #expect(throws: ProjectStoreError.unsupportedVersion(version)) { try store.load(from: url) }
        }
    }

    @Test("a missing image file makes the project damaged")
    func damaged() throws {
        try withFolder { folder in
            let url = folder.appendingPathComponent("Document.scanproject")
            try store.create(sampleConversion(), at: url)
            try FileManager.default.removeItem(at: url.appendingPathComponent("images/figure-001.png"))
            #expect(throws: ProjectStoreError.self) { try store.load(from: url) }
        }
    }

    @Test("an image name that leaves the images folder is refused")
    func unsafeImageName() throws {
        try withFolder { folder in
            var conversion = sampleConversion()
            conversion.images[0].filename = "../evil.png"
            let url = folder.appendingPathComponent("Document.scanproject")
            #expect(throws: ProjectStoreError.invalidImageName("../evil.png")) { try store.create(conversion, at: url) }
            #expect(!FileManager.default.fileExists(atPath: url.path))
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("evil.png").path))
        }
    }
}
