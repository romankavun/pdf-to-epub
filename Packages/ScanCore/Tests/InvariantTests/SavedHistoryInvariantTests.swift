@testable import AppModel
import Conversion
import Corrections
import Foundation
import Testing
import TestSupport

/// What the generated cases went through, to show that the property was not
/// true for want of anything to lose.
private struct Coverage {
    /// Cases that ran to their end without a difference.
    var equalCases = 0
    /// Changes, by kind, that changed the corrections.
    var changes: [Change: Int] = [:]
    /// Times the project was opened again with steps to undo, and to redo.
    var reopenedWithUndo = 0, reopenedWithRedo = 0
    /// Documents that their corrections had changed before everything was undone.
    var changedDocuments = 0
}

/// Two projects of one document, changed alike: one is saved and opened again
/// now and then, its twin is never closed.
@MainActor
private struct Twins {
    private let storage = LiveProjectStorage()
    private let location: URL
    private(set) var reopened: ReviewModel
    let neverClosed: ReviewModel

    init(_ conversion: Conversion, in folder: URL) throws {
        location = try storage.createProject(
            for: conversion, named: UUID().uuidString, in: folder, movingPages: false
        ).location
        neverClosed = ReviewModel(project: ProjectModel(base: conversion))
        reopened = neverClosed
        try reopen()
    }

    /// Closes the saved project and opens it again from its files alone.
    mutating func reopen() throws {
        let saved = try storage.load(from: location)
        reopened = ReviewModel(project: ProjectModel(
            base: saved.conversion, history: saved.history, location: location, storage: storage
        ))
    }

    func requireEqual(_ moment: String) throws {
        let (project, twin) = (reopened.project, neverClosed.project)
        try Property.require(project.saveError == nil, "not saved \(moment)")
        try Property.requireEqual(project.corrections, twin.corrections, "corrections \(moment)")
        try Property.require(project.conversion == twin.conversion, "the documents differ \(moment)")
        try Property.require(project.ignored == twin.ignored, "the ignored blocks differ \(moment)")
        try Property.requireEqual(project.canUndo, twin.canUndo, "whether there is a step to undo \(moment)")
        try Property.requireEqual(project.canRedo, twin.canRedo, "whether there is a step to redo \(moment)")
    }
}

@MainActor
@Suite("Saved undo history")
struct SavedHistoryInvariantTests {
    private let generator = DocumentGenerator(
        text: .misread, layout: .tidy, maximumBlocks: 12, hasFullPageFigures: true
    )

    @Test("a project closed and opened again undoes and redoes to the same documents as one that stayed open")
    func reopeningLosesNoStep() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("invariant-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cases = 100
        var coverage = Coverage()
        Property.check("saved undo history", cases: cases) { random in
            let conversion = generator.conversion(&random)
            var twins = try Twins(conversion, in: folder)
            for step in 0 ..< random.int(1 ... 16) {
                try change(twins, "at step \(step)", &random, &coverage)
                if random.chance(0.3) {
                    try reopen(&twins, &coverage)
                }
            }
            try reopen(&twins, &coverage)
            try undoAndRedoEverything(&twins, base: conversion, &random, &coverage)
            coverage.equalCases += 1
        }
        // A run cut short by a failure, or of one reproduced case, is not
        // expected to cover everything.
        if coverage.equalCases >= cases {
            expectNotVacuous(coverage)
        }
    }

    @Test("undo and redo select a block for every step, and stay for one about the whole document")
    func everyStepIsFound() {
        Property.check("undone steps are found", cases: 200) { random in
            let review = ReviewModel(project: ProjectModel(base: generator.conversion(&random)))
            let person = Person(review: review, vocabulary: generator)
            for _ in 0 ..< random.int(1 ... 16) {
                person.make(random.pick(Change.allCases), &random)
            }
            while review.canUndo {
                try requireFound(review, "undo", &random) { $0.undo() }
            }
            while review.canRedo {
                try requireFound(review, "redo", &random) { $0.redo() }
            }
        }
    }

    /// Takes a `step` from a random page with nothing selected.
    private func requireFound(
        _ review: ReviewModel, _ name: String, _ random: inout SeededGenerator, _ step: (ReviewModel) -> Void
    ) throws {
        let page = random.int(0 ... review.pages.count - 1)
        review.goToPage(page)
        let before = review.project.corrections.corrections
        step(review)
        let changed = review.project.corrections.corrections.difference(from: before)
        let isAboutBlocks = changed.contains { change in
            switch change {
            case .insert(_, .replaceWord, _), .insert(_, .ignoreWord, _),
                 .remove(_, .replaceWord, _), .remove(_, .ignoreWord, _): false
            default: true
            }
        }
        if isAboutBlocks {
            try Property.require(review.selectedItem != nil, "\(name) found no block for \(changed)")
        } else {
            try Property.require(
                review.pageIndex == page && review.selectedItemID == nil, "\(name) moved for \(changed)"
            )
        }
    }

    /// Makes the same random change in both projects.
    private func change(
        _ twins: Twins, _ moment: String, _ random: inout SeededGenerator, _ coverage: inout Coverage
    ) throws {
        let change = random.pick(Change.allCases)
        let before = twins.neverClosed.project.corrections
        var sameRandom = random
        Person(review: twins.neverClosed, vocabulary: generator).make(change, &random)
        Person(review: twins.reopened, vocabulary: generator).make(change, &sameRandom)
        try twins.requireEqual("after \(change) \(moment)")
        if twins.neverClosed.project.corrections != before {
            coverage.changes[change, default: 0] += 1
        }
    }

    private func reopen(_ twins: inout Twins, _ coverage: inout Coverage) throws {
        try twins.reopen()
        try twins.requireEqual("after opening again")
        coverage.reopenedWithUndo += twins.reopened.canUndo ? 1 : 0
        coverage.reopenedWithRedo += twins.reopened.canRedo ? 1 : 0
    }

    private func undoAndRedoEverything(
        _ twins: inout Twins, base: Conversion, _ random: inout SeededGenerator, _ coverage: inout Coverage
    ) throws {
        coverage.changedDocuments += twins.reopened.project.conversion == base ? 0 : 1
        while twins.neverClosed.canUndo {
            twins.neverClosed.undo()
            twins.reopened.undo()
            try twins.requireEqual("while undoing everything")
            if random.chance(0.2) {
                try reopen(&twins, &coverage)
            }
        }
        try Property.require(twins.reopened.project.corrections.isEmpty, "corrections are left with all undone")
        try Property.require(twins.reopened.project.conversion == base, "all undone is not the recognized document")
        try reopen(&twins, &coverage)
        while twins.neverClosed.canRedo {
            twins.neverClosed.redo()
            twins.reopened.redo()
            try twins.requireEqual("while redoing everything")
        }
    }

    private func expectNotVacuous(_ coverage: Coverage) {
        for change in Change.allCases {
            #expect(coverage.changes[change, default: 0] > 0, "\(change) never changed a document")
        }
        #expect(coverage.reopenedWithUndo > 0)
        #expect(coverage.reopenedWithRedo > 0)
        #expect(coverage.changedDocuments > 0)
    }
}
