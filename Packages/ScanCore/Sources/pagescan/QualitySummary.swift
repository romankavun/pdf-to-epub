import Quality

/// What looks wrong in a conversion, as `pagescan` prints it after the counts.
enum QualitySummary {
    /// Both totals, also when they are zero, so that runs can be compared.
    static func line(for report: QualityReport) -> String {
        "  suspicious words: \(report.suspiciousWords), "
            + "pages that may have lost their text: \(report.pagesThatMayHaveLostText)"
    }
}
