/// The user's corrections as they are now, with the steps that led to them
/// and the steps taken back: what *Undo* and *Redo* walk through.
///
/// Each step is kept as the difference between two neighbouring states, so a
/// history takes room for what changed and not for every state in full
/// (ADR 0015). It is saved and read as one value with the corrections it
/// belongs to; steps that do not lead to them are dropped when it is read.
public struct CorrectionHistory: Sendable, Equatable {
    /// What one change did to the list of corrections, from the earlier state
    /// to the later one.
    private typealias Step = CollectionDifference<Correction>

    /// The corrections as they are now.
    public private(set) var current: CorrectionSet
    /// The steps that led to ``current``, newest last.
    private var done: [Step] = []
    /// The steps taken back by ``undo()``, newest last.
    private var undone: [Step] = []

    /// A history that starts at `corrections`, with nothing to undo or redo.
    public init(_ corrections: CorrectionSet = CorrectionSet()) {
        current = corrections
    }

    /// Whether ``undo()`` has a step to take back.
    public var canUndo: Bool {
        !done.isEmpty
    }

    /// Whether ``redo()`` has a step to bring back.
    public var canRedo: Bool {
        !undone.isEmpty
    }

    /// Makes `corrections` the current state, as one step, and drops the steps
    /// that could be redone. Returns whether that was a change: recording the
    /// state it already has does nothing.
    @discardableResult
    public mutating func record(_ corrections: CorrectionSet) -> Bool {
        guard corrections != current else { return false }
        done.append(corrections.corrections.difference(from: current.corrections))
        undone = []
        current = corrections
        return true
    }

    /// Goes back to the state before the last step. Returns the corrections
    /// that differ between the two states; none when there is no step.
    @discardableResult
    public mutating func undo() -> [Correction] {
        guard let step = done.popLast(), let earlier = current.corrections.fitting(step.inverse()) else { return [] }
        current = CorrectionSet(corrections: earlier)
        undone.append(step)
        return step.corrections
    }

    /// Brings back the step taken back last. Returns the corrections that
    /// differ between the two states; none when there is no step.
    @discardableResult
    public mutating func redo() -> [Correction] {
        guard let step = undone.popLast(), let later = current.corrections.fitting(step) else { return [] }
        current = CorrectionSet(corrections: later)
        done.append(step)
        return step.corrections
    }

    /// Whether every step can be taken back, and brought back again, from the
    /// current state.
    private var fits: Bool {
        var state: [Correction]? = current.corrections
        for step in done.reversed() {
            state = state?.fitting(step.inverse())
        }
        guard state != nil else { return false }
        state = current.corrections
        for step in undone.reversed() {
            state = state?.fitting(step)
        }
        return state != nil
    }
}

extension CorrectionHistory: Codable {
    private enum CodingKeys: String, CodingKey {
        case corrections
        case done = "undo"
        case undone = "redo"
    }

    /// Reads the corrections and their steps. Steps that cannot be read, or
    /// that do not fit the corrections (a file changed by hand), are all
    /// dropped: losing what could be undone is better than not reaching the
    /// corrections.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let corrections = try CorrectionSet(corrections: container.decode([Correction].self, forKey: .corrections))
        self.init(corrections)
        guard let done = try? container.decode([Step].self, forKey: .done),
              let undone = try? container.decode([Step].self, forKey: .undone) else { return }
        (self.done, self.undone) = (done, undone)
        if !fits {
            self = CorrectionHistory(corrections)
        }
    }

    /// Writes the corrections as a plain list, with the steps beside them.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(current.corrections, forKey: .corrections)
        try container.encode(done, forKey: .done)
        try container.encode(undone, forKey: .undone)
    }
}

private extension CollectionDifference<Correction> {
    /// The corrections that came or went.
    var corrections: [Correction] {
        map { change in
            switch change {
            case let .insert(_, correction, _), let .remove(_, correction, _): correction
            }
        }
    }
}

private extension [Correction] {
    /// The list with `step` applied; `nil` when the step was not made from
    /// this list. The standard `applying(_:)` does not notice a removed
    /// element that is another one here, and can trap on an offset far
    /// outside the list, both of which a file changed by hand may have.
    func fitting(_ step: CollectionDifference<Correction>) -> [Correction]? {
        let count = count - step.removals.count + step.insertions.count
        let isMadeFromThis = step.allSatisfy { change in
            switch change {
            case let .remove(offset, correction, _): indices.contains(offset) && self[offset] == correction
            case let .insert(offset, _, _): (0 ..< Swift.max(count, 0)).contains(offset)
            }
        }
        return isMadeFromThis ? applying(step) : nil
    }
}
