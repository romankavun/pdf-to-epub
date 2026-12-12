import Conversion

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
        project.map { ReviewModel(project: $0) }
    }
}

extension ConversionModel {
    /// Counts the words of `project` now and after each of its changes.
    func follow(_ project: ProjectModel?) {
        project?.onChange = { [weak self] in self?.recount() }
        recount()
    }

    /// Counts the words of the corrected document, without the project's
    /// ignored words, off the main actor. A count overtaken by a newer
    /// change is dropped.
    private func recount() {
        countingTask?.cancel()
        countedSummary = nil
        guard let project else {
            countingTask = nil
            return
        }
        let (conversion, ignoredWords) = (project.conversion, project.ignoredWords)
        countingTask = Task { [weak self] in
            let counted = await Task.detached {
                ConversionSummary(countingWordsOf: conversion, ignoring: ignoredWords)
            }.value
            guard !Task.isCancelled else { return }
            self?.countedSummary = counted
        }
    }
}
