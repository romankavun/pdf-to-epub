@testable import AppModel
import Conversion
import Corrections
import DocumentModel
import Foundation
import LayoutAnalysis
import ProjectStore
import Testing
import TestSupport

private func conversion() -> Conversion {
    let document = Document(
        metadata: DocumentMetadata(identifier: "urn:test", title: "T", author: nil, language: "uk"),
        chapters: [Chapter(title: "C", blocks: [
            .paragraph(["Ось слово тут."]),
            .paragraph(["Ось сл0во тут і w0rd."]),
            .figure(Figure(imageID: "f", alternativeText: "", caption: ["Підпис б1ля фото"])),
            .paragraph(["Сл0во знову, сл0во."]),
        ])],
        notes: [Note(id: "n", label: "1", content: ["Ось Журавeль."])]
    )
    let area = CGRect(x: 0.05, y: 0.1, width: 0.9, height: 0.1)
    return Conversion(
        placing: document,
        pageURLs: [URL(fileURLWithPath: "/pages/1.png"), URL(fileURLWithPath: "/pages/2.png")],
        blockSources: [
            BlockSource(page: 0, box: area), BlockSource(page: 0, box: area.offsetBy(dx: 0, dy: 0.3)),
            BlockSource(page: 1, box: area), BlockSource(page: 1, box: area.offsetBy(dx: 0, dy: 0.5)),
        ],
        noteSources: [BlockSource(page: 1, box: area.offsetBy(dx: 0, dy: 0.3))]
    )
}

@MainActor
@Suite("Suspicious words in the review")
struct ReviewSuspiciousWordTests {
    @Test("suspicious words are counted in paragraphs, captions and notes, per block and in all")
    func counts() {
        let model = ReviewModel(conversion: conversion())

        #expect(model.issueCount == 6)
        #expect(model.flaggedItemCount == 4)
        let second = model.pages[0].items[1]
        #expect(second.issueCount == 2)
        #expect(second.runs.compactMap(\.reason) == [.digitInsideWord, .digitInsideWord])
    }

    @Test("the summary counts the same words as the review")
    func summary() {
        #expect(ConversionSummary(countingWordsOf: conversion(), ignoring: []).suspiciousWords == 6)
    }

    @Test("a flagged word offers a suggestion and is replaced through a correction, offered for the whole document")
    func quickFix() throws {
        let model = ReviewModel(conversion: conversion())
        let item = try #require(model.pages[0].items.first { $0.id == .block(1) })
        let index = try #require(item.runs.firstIndex { $0.text == "сл0во" })

        #expect(model.suggestion(forRunAt: index, in: .block(1)) == "слово")
        model.replaceRun(at: index, in: .block(1), with: "слово")

        let fixed = try #require(model.pages[0].items.first { $0.id == .block(1) })
        #expect(fixed.runs.map(\.text).joined() == "Ось слово тут і w0rd.")
        #expect(fixed.issueCount == 1)
        #expect(model.issueCount == 5)
        #expect(model.project.corrections.corrections.count == 1)
        #expect(model.proposal == .word(find: "сл0во", replacement: "слово", occurrences: 1))
    }

    @Test("a run that is not flagged has no suggestion and is left alone")
    func unflaggedRun() {
        let model = ReviewModel(conversion: conversion())

        #expect(model.suggestion(forRunAt: 0, in: .block(0)) == nil)
        model.replaceRun(at: 0, in: .block(0), with: "x")
        #expect(model.project.corrections.corrections.isEmpty)
    }

    @Test("ignoring a flagged word unflags it everywhere, in any case")
    func ignoreWord() throws {
        let model = ReviewModel(conversion: conversion())
        let item = try #require(model.pages[0].items.first { $0.id == .block(1) })
        let index = try #require(item.runs.firstIndex { $0.text == "сл0во" })

        model.ignoreWord(inRunAt: index, of: .block(1))

        // Every "сл0во" and "Сл0во" is gone; "w0rd" and the others stay.
        #expect(model.issueCount == 3)
        #expect(model.flaggedItemCount == 3)
        #expect(model.pages[0].items.first { $0.id == .block(1) }?.issueCount == 1)
        #expect(model.project.corrections.corrections == [.ignoreWord("сл0во")])
        #expect(model.project.conversion == conversion())
    }

    @Test("an ignored word stays ignored in a review opened later on the same project")
    func ignoredWordsAreKept() {
        let project = ProjectModel(base: conversion(), storage: NoStorage())
        let model = ReviewModel(project: project)
        let item = model.pages[0].items[1]
        let index = item.runs.firstIndex { $0.reason == .digitInsideWord } ?? 0
        model.ignoreWord(inRunAt: index, of: item.id)
        #expect(model.issueCount == 3)
        #expect(project.ignoredWords.count == 1)

        let reopened = ReviewModel(project: project)
        #expect(reopened.issueCount == 3)
        #expect(reopened.ignoredWords == project.ignoredWords)
    }
}

private struct NoStorage: ProjectPersisting {
    func isProject(at _: URL) -> Bool {
        false
    }

    func createProject(
        for _: Conversion, named _: String, in _: URL, movingPages _: Bool
    ) throws -> (location: URL, conversion: Conversion) {
        throw CocoaError(.fileNoSuchFile)
    }

    func load(from _: URL) throws -> Project {
        throw CocoaError(.fileNoSuchFile)
    }

    func save(_: CorrectionHistory, to _: URL) throws {}
    func discardProject(at _: URL) throws {}
}
