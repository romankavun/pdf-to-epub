@testable import AppModel
import Testing

/// What every command that changes the project has in common.
@MainActor
@Suite("ReviewModel commands")
struct ReviewCommandTests {
    /// A review with a proposal pending and another block open in the editor.
    private func reviewWithProposalAndEditor() -> ReviewModel {
        let model = ReviewModel(project: ProjectModel(base: projectConversion()))
        model.select(itemID: .block(0))
        model.setSelectedType(.heading(level: 2))
        model.goToPage(1)
        model.select(itemID: .block(2))
        model.beginEditing()
        return model
    }

    private func flaggedRun(of model: ReviewModel) -> Int {
        model.selectedItem?.runs.firstIndex { $0.reason != nil } ?? -1
    }

    @Test("a command on the selected block closes its editor and drops the pending proposal")
    func selectedBlockCommands() {
        let commands: [(name: String, run: (ReviewModel) -> Void)] = [
            ("type", { $0.setSelectedType(.ignored) }),
            ("reset", { $0.resetSelectedType() }),
            ("merge", { $0.mergeSelectedWithNext() }),
            ("split", { $0.splitEditing(atDraftOffset: 9) }),
            ("ignore word", { $0.ignoreWord(inRunAt: flaggedRun(of: $0), of: .block(2)) }),
            ("undo", { $0.undo() }),
        ]
        for command in commands {
            let model = reviewWithProposalAndEditor()
            #expect(model.isEditing && model.proposal != nil)
            command.run(model)
            #expect(!model.isEditing, "\(command.name)")
            #expect(model.proposal == nil, "\(command.name)")
        }
    }

    @Test("a change made elsewhere keeps the unsaved text in the editor")
    func draftSurvives() {
        let replacement = ReviewModel.Proposal.word(find: "Журавeль", replacement: "Журавель", occurrences: 2)
        let commands: [(name: String, run: (ReviewModel, _ flagged: Int) -> Void)] = [
            ("apply to all", { model, _ in model.acceptTypeProposalForAll() }),
            ("replace everywhere", { model, _ in
                model.proposal = replacement
                model.acceptWordProposal()
            }),
            ("ignore word", { $0.ignoreWord(inRunAt: $1, of: .block(2)) }),
            ("quick fix", { $0.replaceRun(at: $1, in: .block(2), with: "Журавель") }),
        ]
        for command in commands {
            let model = reviewWithProposalAndEditor()
            let flagged = flaggedRun(of: model)
            model.select(itemID: .block(4))
            model.beginEditing()
            model.draft = "Not saved yet"
            let corrections = model.project.corrections

            command.run(model, flagged)

            #expect(model.project.corrections != corrections, "\(command.name)")
            #expect(model.editingItemID == .block(4), "\(command.name)")
            #expect(model.draft == "Not saved yet", "\(command.name)")
        }
    }

    @Test("a quick fix closes the editor and replaces the pending proposal with its own")
    func quickFixProposal() {
        let model = reviewWithProposalAndEditor()
        model.replaceRun(at: flaggedRun(of: model), in: .block(2), with: "Журавель")
        #expect(!model.isEditing)
        #expect(model.proposal == .word(find: "Журавeль", replacement: "Журавель", occurrences: 1))
    }

    @Test("saving an unchanged text closes the editor and leaves the proposal and the project alone")
    func unchangedText() {
        let model = reviewWithProposalAndEditor()
        let corrections = model.project.corrections
        model.commitEditing()
        #expect(!model.isEditing)
        #expect(model.proposal != nil)
        #expect(model.project.corrections == corrections)
    }

    @Test("a split with nothing on one side is refused: the editor closes and nothing is recorded")
    func refusedSplit() {
        let model = reviewWithProposalAndEditor()
        let corrections = model.project.corrections
        model.splitEditing(atDraftOffset: 0)
        #expect(!model.isEditing)
        #expect(model.project.corrections == corrections)
    }

    @Test("commands that cannot run leave the editor and the proposal alone")
    func impossibleCommands() {
        let model = reviewWithProposalAndEditor()
        model.draft = "Changed"
        model.splitEditing(atDraftOffset: 3)
        model.redo()
        model.ignoreWord(inRunAt: 99, of: .block(2))
        #expect(model.isEditing)
        #expect(model.draft == "Changed")
        #expect(model.proposal != nil)

        // The last block has nothing to merge with.
        model.select(itemID: .block(4))
        model.beginEditing()
        model.mergeSelectedWithNext()
        #expect(model.isEditing)
        #expect(model.proposal != nil)
    }

    @Test("choosing no block of a proposal only drops it")
    func chooseNone() {
        let model = reviewWithProposalAndEditor()
        model.acceptTypeProposal(for: [])
        #expect(model.proposal == nil)
        #expect(model.isEditing)
    }
}
