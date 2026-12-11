import AppModel
import SwiftUI
import TextReview

/// Application entry point. The app is a thin shell over the `ScanCore`
/// package; conversion logic lives there, not here.
@main
struct PDFToEPUBApp: App {
    /// The system dictionary judges words for the summary and the review alike.
    @State private var model = ConversionModel(
        detector: SuspiciousWordDetector(spellChecker: SystemSpellChecker())
    )

    var body: some Scene {
        WindowGroup {
            ContentView(model: model, hooks: .current)
        }
    }
}
