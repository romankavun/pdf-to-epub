import Conversion
import TextReview

/// What the finished document is made of, counted again after every change
/// of its corrections, and the review that edits it.
public extension ConversionModel {
    /// What the document, with its corrections applied, is made of; `nil`
    /// until a conversion finished or a project was opened. Suspicious words
    /// are not counted here (see ``countedSummary``).
    var summary: ConversionSummary? {
        project.map { ConversionSummary($0.conversion) }
    }

    /// A review of the open project; `nil` while there is none.
    func makeReview() -> ReviewModel? {
        project.map { ReviewModel(project: $0, detector: detector) }
    }
}

extension ConversionModel {
    /// Counts the words of `project` now and after each of its changes.
    func follow(_ project: ProjectModel?) {
        project?.onChange = { [weak self] in self?.recount() }
        recount()
    }

    /// Counts the corrected document off the main actor, which asks the
    /// spell checker about every word. A count overtaken by a newer change
    /// is dropped.
    private func recount() {
        countingTask?.cancel()
        countedSummary = nil
        guard let conversion = project?.conversion else {
            countingTask = nil
            return
        }
        let detector = detector
        countingTask = Task { [weak self] in
            let counted = await Task.detached { ConversionSummary(conversion, detector: detector) }.value
            guard !Task.isCancelled else { return }
            self?.countedSummary = counted
        }
    }
}
