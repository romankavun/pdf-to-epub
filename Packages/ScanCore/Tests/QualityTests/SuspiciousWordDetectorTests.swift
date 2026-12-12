@testable import Quality
import Testing

private typealias Segment = SuspiciousWordDetector.Segment

@Suite("SuspiciousWordDetector")
struct SuspiciousWordDetectorTests {
    private let detector = SuspiciousWordDetector()

    @Test("ordinary text in either language is one unmarked segment")
    func cleanText() {
        let text = "Звичайний текст, plain text — 1990."
        #expect(detector.segments(of: text) == [Segment(text: text)])
        #expect(detector.segments(of: "").isEmpty)
    }

    @Test("a word mixing Latin and Cyrillic letters is suspicious")
    func mixedScript() {
        // The "o" is Latin: a classic look-alike substitution.
        #expect(detector.segments(of: "Він читав Журавeль уголос.") == [
            Segment(text: "Він читав "),
            Segment(text: "Журавeль", reason: .mixedScript),
            Segment(text: " уголос."),
        ])
    }

    @Test("a digit between letters is suspicious")
    func digitInsideWord() {
        #expect(detector.segments(of: "сл0во and b1ue") == [
            Segment(text: "сл0во", reason: .digitInsideWord),
            Segment(text: " and "),
            Segment(text: "b1ue", reason: .digitInsideWord),
        ])
    }

    @Test("digits at the edge of a word or beside a hyphen are normal")
    func legitimateDigits() {
        let text = "У 1990-х, 3D, 2nd, Т-34 і A4."
        #expect(detector.segments(of: text) == [Segment(text: text)])
    }

    @Test("an apostrophe inside a word does not split it")
    func apostrophes() {
        let text = "п'ять об’єктів, don't"
        #expect(detector.segments(of: text) == [Segment(text: text)])
        #expect(detector.segments(of: "об’єkт") == [Segment(text: "об’єkт", reason: .mixedScript)])
    }

    @Test("mixed script wins when a word breaks both rules")
    func precedence() {
        #expect(detector.segments(of: "сл0вo") == [Segment(text: "сл0вo", reason: .mixedScript)])
    }

    @Test("a misread word of plausible letters is not flagged: no rule knows the vocabulary")
    func nearWords() {
        let text = "Він читав докмент, thc rcady."
        #expect(detector.segments(of: text) == [Segment(text: text)])
    }

    @Test("an ignored word stays in the text around it, in any case")
    func ignored() {
        #expect(detector.segments(of: "Сл0во і сл0во, w0rd", ignoring: ["сл0во"]) == [
            Segment(text: "Сл0во і сл0во, "),
            Segment(text: "w0rd", reason: .digitInsideWord),
        ])
    }

    @Test("a look-alike letter from the wrong alphabet is turned into the word's own")
    func mixedScriptSuggestion() {
        // Latin "e" in a Cyrillic word, and Cyrillic "о" in a Latin one.
        #expect(detector.suggestion(for: "Журавeль", reason: .mixedScript) == "Журавель")
        #expect(detector.suggestion(for: "dоcuments", reason: .mixedScript) == "documents")
    }

    @Test("a digit that looks like a letter is turned into it")
    func digitSuggestion() {
        #expect(detector.suggestion(for: "сл0во", reason: .digitInsideWord) == "слово")
        #expect(detector.suggestion(for: "d0cument", reason: .digitInsideWord) == "document")
        // A digit with no look-alike letter offers nothing.
        #expect(detector.suggestion(for: "сл7во", reason: .digitInsideWord) == nil)
    }
}
