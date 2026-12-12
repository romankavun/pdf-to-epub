import CoreGraphics
import Corrections
import Foundation
import LayoutAnalysis
import Testing

private func anchor(_ number: Int) -> BlockAnchor {
    BlockAnchor(page: number / 10, box: CGRect(x: 0.1, y: 0.1 * Double(number % 10), width: 0.8, height: 0.07))
}

/// The states a person goes through: each is the one before it and one more
/// decision, some of which replace or drop earlier ones.
private func states() -> [CorrectionSet] {
    var set = CorrectionSet()
    var states = [set]
    func step(_ change: (inout CorrectionSet) -> Void) {
        change(&set)
        states.append(set)
    }
    step { $0.setType(.heading(level: 1), for: anchor(0)) }
    step { $0.setText(from: "Опe", to: "One", for: anchor(1)) }
    step { $0.setType(.heading(level: 2), for: anchor(0)) }
    step { $0.ignoreWord("сл0во") }
    step { $0.merge(anchor(1), with: anchor(2), texts: ("Опe", "two")) }
    step { $0.split(anchor(0), at: 3, of: "Uno due") }
    step { $0.replaceWord("a", with: "b") }
    return states
}

private func history(of states: [CorrectionSet]) -> CorrectionHistory {
    var history = CorrectionHistory(states[0])
    for state in states.dropFirst() {
        history.record(state)
    }
    return history
}

private func reopened(_ history: CorrectionHistory) throws -> CorrectionHistory {
    try JSONDecoder().decode(CorrectionHistory.self, from: JSONEncoder().encode(history))
}

@Suite("CorrectionHistory")
struct CorrectionHistoryTests {
    @Test("a new history has the corrections it was given and no steps")
    func new() {
        var history = CorrectionHistory(states()[2])
        #expect(history.current == states()[2])
        #expect(!history.canUndo && !history.canRedo)
        let (undone, redone) = (history.undo(), history.redo())
        #expect(undone.isEmpty && redone.isEmpty)
        #expect(history.current == states()[2])
    }

    @Test("undo goes back through every state, and redo forward again")
    func undoAndRedo() {
        let states = states()
        var history = history(of: states)
        for state in states.dropLast().reversed() {
            #expect(history.canUndo)
            history.undo()
            #expect(history.current == state)
        }
        #expect(!history.canUndo)
        for state in states.dropFirst() {
            #expect(history.canRedo)
            history.redo()
            #expect(history.current == state)
        }
        #expect(!history.canRedo)
    }

    @Test("undo and redo name the corrections that came or went")
    func changedCorrections() {
        var history = history(of: Array(states().prefix(4)))
        let retypes: [Correction] = [
            .retype(anchor(0), to: .heading(level: 1)),
            .retype(anchor(0), to: .heading(level: 2)),
        ]
        let (undone, redone) = (history.undo(), history.redo())
        #expect(undone == retypes && redone == retypes)
        history.undo()
        let edit = history.undo()
        #expect(edit == [.edit(anchor(1), from: "Опe", to: "One")])
    }

    @Test("a new state drops the steps that could be redone")
    func recordDropsRedo() {
        let states = states()
        var history = history(of: states)
        history.undo()
        history.undo()
        let isChange = history.record(states[1])
        #expect(isChange)
        #expect(!history.canRedo)
        #expect(history.current == states[1])
        history.undo()
        #expect(history.current == states[states.count - 3])
    }

    @Test("recording the state it has is not a step and keeps what can be redone")
    func recordSameState() {
        var history = history(of: states())
        history.undo()
        let isChange = history.record(history.current)
        #expect(!isChange)
        #expect(history.canRedo)
    }

    @Test("a saved history comes back equal, and undoes and redoes the same")
    func codable() throws {
        let states = states()
        var original = history(of: states)
        original.undo()
        original.undo()
        var copy = try reopened(original)
        #expect(copy == original)
        copy.redo()
        copy.redo()
        #expect(copy.current == states.last)
        for state in states.dropLast().reversed() {
            copy.undo()
            #expect(copy.current == state)
        }
        #expect(!copy.canUndo)
    }

    @Test("the saved size grows with the number of steps, not with its square")
    func savedSize() throws {
        func size(steps: Int) throws -> Int {
            var set = CorrectionSet()
            var history = CorrectionHistory()
            for number in 0 ..< steps {
                set.setText(from: "recognized", to: "corrected", for: anchor(number))
                history.record(set)
            }
            return try JSONEncoder().encode(history).count
        }
        let (some, many) = try (size(steps: 100), size(steps: 800))
        // Eight times the steps; copies of every state would take about 60 times.
        #expect(Double(many) / Double(some) < 9)
    }
}

@Suite("CorrectionHistory from a changed file")
struct DamagedCorrectionHistoryTests {
    /// The history after `change` was made to its JSON by hand.
    private func edited(
        _ history: CorrectionHistory, _ change: (inout [String: Any]) throws -> Void
    ) throws -> CorrectionHistory {
        var json = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(history)) as? [String: Any]
        )
        try change(&json)
        return try JSONDecoder().decode(CorrectionHistory.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func undone() -> CorrectionHistory {
        var history = history(of: states())
        history.undo()
        return history
    }

    /// `steps` with the offset of every change replaced.
    private func moved(_ steps: Any?, to offset: Int) throws -> [[String: Any]] {
        try #require(steps as? [[String: [[String: Any]]]]).map { step in
            step.mapValues { changes in
                changes.map { $0.merging(["offset": offset]) { $1 } }
            }
        }
    }

    @Test("corrections that the steps do not lead to are kept without the steps")
    func otherCorrections() throws {
        for removed in [0, 2] {
            let history = try edited(undone()) { json in
                var corrections = try #require(json["corrections"] as? [Any])
                corrections.remove(at: removed)
                json["corrections"] = corrections
            }
            #expect(history.current.corrections.count == undone().current.corrections.count - 1)
            #expect(!history.canUndo && !history.canRedo)
        }
    }

    @Test("steps at places the corrections do not have are dropped", arguments: ["undo", "redo"], [-1, 99, Int.max])
    func impossiblePlaces(steps: String, offset: Int) throws {
        let history = try edited(undone()) { $0[steps] = try moved($0[steps], to: offset) }
        #expect(history == CorrectionHistory(undone().current))
    }

    @Test("a history that cannot be read at all is dropped", arguments: ["undo", "redo"])
    func unreadable(steps: String) throws {
        for value in ["nonsense", [["insertions": 1]]] as [Any] {
            #expect(try edited(undone()) { $0[steps] = value } == CorrectionHistory(undone().current))
        }
        #expect(try edited(undone()) { $0[steps] = nil } == CorrectionHistory(undone().current))
    }

    @Test("corrections that cannot be read are an error, not an empty set")
    func unreadableCorrections() {
        #expect(throws: DecodingError.self) { try edited(undone()) { $0["corrections"] = "nonsense" } }
    }
}
