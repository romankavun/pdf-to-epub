@testable import AppModel
import Conversion
import Corrections
import DocumentModel
import Foundation
import LayoutAnalysis
import ProjectStore
import Testing

@MainActor
@Suite("ConversionModel projects")
struct ConversionModelProjectTests {
    private let storage = FakeStorage()
    private let pipeline = FakePipeline()
    private let projectURL = URL(fileURLWithPath: "/documents/Sample.scanproject")

    private func finishedModel() async -> ConversionModel {
        let model = ConversionModel(pipeline: pipeline, storage: storage)
        model.open(folder: folder)
        model.start()
        await model.conversionTask?.value
        return model
    }

    @Test("a finished conversion becomes a project saved beside the folder")
    func createsProject() async {
        let model = await finishedModel()
        #expect(model.project?.location == projectURL)
        #expect(model.project?.base == fakeConversion())
        #expect(storage.created == [fakeConversion()])
        #expect(model.projectError == nil)
    }

    @Test("when the project cannot be written the document is still usable and the reason is reported")
    func projectCreationFails() async {
        storage.createFailure = StorageFailure()
        let model = await finishedModel()
        #expect(model.project?.location == nil)
        #expect(model.projectError == "disk full")
        #expect(model.phase == .finished(fakeConversion()))
    }

    @Test("the exported document has the corrections applied")
    func exportsCorrectedDocument() async {
        let model = await finishedModel()
        model.project?.replaceWord("Text", with: "Fixed")
        await model.export(to: URL(fileURLWithPath: "/tmp/Sample.epub"))
        #expect(pipeline.documents.values.first?.blocks == [.paragraph(["Fixed."])])
    }

    @Test("opening a project folder loads its document, corrections and metadata instead of converting")
    func opensProject() {
        var corrections = CorrectionSet()
        corrections.replaceWord("Text", with: "Fixed")
        var conversion = fakeConversion(title: "Saved title")
        conversion.pageURLs = threePages
        conversion.metadata.author = "Author"
        conversion.metadata.language = "en"
        storage.projects[projectURL] = Project(conversion: conversion, history: CorrectionHistory(corrections))
        let model = ConversionModel(pipeline: pipeline, storage: storage)

        model.open(projectURL)

        #expect(model.phase == .finished(conversion))
        #expect(model.project?.location == projectURL)
        #expect(model.project?.conversion.document.blocks == [.paragraph(["Fixed."])])
        #expect(model.input?.path == folder.path)
        #expect(model.pageCount == 3)
        #expect(model.title == "Saved title" && model.author == "Author" && model.language == "en")
    }

    @Test("a project that cannot be read is reported and nothing is left open")
    func openFails() {
        storage.projects[projectURL] = nil
        let model = ConversionModel(pipeline: pipeline, storage: FailingLoadStorage())
        model.open(projectURL)
        #expect(model.phase == .failed(.other("disk full")))
        #expect(model.project == nil)
    }

    @Test("a project saved in an older format is reported as such, so the user can start over from its source")
    func openOlderFormat() {
        let model = ConversionModel(
            pipeline: pipeline, storage: FailingLoadStorage(failure: ProjectStoreError.unsupportedVersion(2))
        )
        model.open(projectURL)
        #expect(model.phase == .failed(.projectFormatOutdated))
        #expect(model.project == nil)
        let newer = ConversionModel(
            pipeline: pipeline, storage: FailingLoadStorage(failure: ProjectStoreError.unsupportedVersion(99))
        )
        newer.open(projectURL)
        #expect(newer.phase == .failed(.other(String(describing: ProjectStoreError.unsupportedVersion(99)))))
    }

    @Test("opening a plain folder through the same entry point converts as before")
    func opensFolder() {
        let model = ConversionModel(pipeline: pipeline, storage: storage)
        model.open(folder)
        #expect(model.phase == .ready)
    }

    @Test("opening another folder drops the project")
    func dropsProject() async {
        let model = await finishedModel()
        model.open(folder: URL(fileURLWithPath: "/documents/Eneida"))
        #expect(model.project == nil)
        #expect(model.projectError == nil)
    }
}

@MainActor
@Suite("Projects on disk")
struct ProjectOnDiskTests {
    @Test("corrections survive closing and reopening the project, and opening the scans again finds it")
    func survivesReopening() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let scans = root.appendingPathComponent("Document")
        try FileManager.default.createDirectory(at: scans, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let pipeline = FakePipeline(pages: .success([scans.appendingPathComponent("1.png")]))

        let model = ConversionModel(pipeline: pipeline, storage: LiveProjectStorage())
        model.open(folder: scans)
        model.start()
        await model.conversionTask?.value
        let location = try #require(model.project?.location)
        #expect(location.lastPathComponent == "Document.scanproject")
        model.project?.replaceWord("Text", with: "Fixed")

        let reopened = ConversionModel(pipeline: pipeline, storage: LiveProjectStorage())
        reopened.open(location)
        #expect(reopened.project?.conversion.document.blocks == [.paragraph(["Fixed."])])
        #expect(reopened.project?.base.document.blocks == [.paragraph(["Text."])])

        let second = ConversionModel(pipeline: pipeline, storage: LiveProjectStorage())
        second.open(folder: scans)
        #expect(second.existingProject?.standardizedFileURL == location.standardizedFileURL)
    }

    @Test("what was done before closing a project can be undone and redone after opening it again")
    func undoSurvivesReopening() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = LiveProjectStorage()
        let created = try storage.createProject(
            for: projectConversion(), named: "Document", in: root, movingPages: false
        )
        func reopened() throws -> ProjectModel {
            let model = ConversionModel(pipeline: FakePipeline(), storage: storage)
            model.open(created.location)
            return try #require(model.project)
        }
        let sources = projectConversion().locatedBlocks.map(\.source)

        let first = try reopened()
        first.setType(.heading(level: 1), for: BlockAnchor(sources[0]))
        let typed = first.conversion
        first.merge(BlockAnchor(sources[1]), with: BlockAnchor(sources[2]))
        let merged = first.conversion

        let second = try reopened()
        #expect(second.canUndo && !second.canRedo)
        second.undo()
        #expect(second.conversion == typed)

        let third = try reopened()
        #expect(third.conversion == typed)
        third.redo()
        #expect(third.conversion == merged && !third.canRedo)
        third.undo()
        third.undo()
        #expect(third.conversion == projectConversion() && !third.canUndo)
    }
}

private struct FailingLoadStorage: ProjectPersisting {
    var failure: any Error = StorageFailure()

    func isProject(at _: URL) -> Bool {
        true
    }

    func createProject(
        for _: Conversion, named _: String, in _: URL, movingPages _: Bool
    ) throws -> (location: URL, conversion: Conversion) {
        throw StorageFailure()
    }

    func load(from _: URL) throws -> Project {
        throw failure
    }

    func save(_: CorrectionHistory, to _: URL) throws {}
    func discardProject(at _: URL) throws {}
}
