/// Finds words that OCR has probably misread, by rules that work the same for
/// Ukrainian and English. They know no vocabulary (ADR 0013): a misreading
/// made of plausible letters ("докмент") is not found.
///
/// A flagged word is a suggestion to look, not a verdict: "H2O" is flagged
/// too.
public struct SuspiciousWordDetector: Sendable {
    /// Why a word was flagged.
    public enum Reason: Sendable, Equatable {
        /// Latin and Cyrillic letters in one word: a look-alike letter from
        /// the wrong alphabet ("Журавeль" with a Latin "o").
        case mixedScript
        /// A digit with letters on both sides: a letter read as a digit
        /// ("сл0во").
        case digitInsideWord
    }

    /// A stretch of text that is either one suspicious word or everything
    /// between two of them.
    public struct Segment: Sendable, Equatable {
        public var text: String
        /// `nil` for text with nothing to flag.
        public var reason: Reason?

        public init(text: String, reason: Reason? = nil) {
            self.text = text
            self.reason = reason
        }
    }

    public init() {}

    /// Splits `text` so that every suspicious word is a segment of its own.
    /// The segments joined together give `text` back.
    public func segments(of text: String) -> [Segment] {
        var segments: [Segment] = []
        var plain = ""
        var wordStart: String.Index?
        func endWord(at end: String.Index) {
            guard let start = wordStart else { return }
            wordStart = nil
            let word = text[start ..< end]
            guard let reason = reason(for: word) else {
                plain += word
                return
            }
            if !plain.isEmpty {
                segments.append(Segment(text: plain))
                plain = ""
            }
            segments.append(Segment(text: String(word), reason: reason))
        }
        for index in text.indices {
            let character = text[index]
            let next = text.index(after: index)
            let inWord = character.isLetter || character.isNumber
                || (Self.apostrophes.contains(character) && wordStart != nil
                    && next < text.endIndex && text[next].isLetter)
            if inWord {
                wordStart = wordStart ?? index
            } else {
                endWord(at: index)
                plain.append(character)
            }
        }
        endWord(at: text.endIndex)
        if !plain.isEmpty {
            segments.append(Segment(text: plain))
        }
        return segments
    }

    /// The number of suspicious words in `text`.
    public func suspiciousWordCount(in text: String) -> Int {
        segments(of: text).count { $0.reason != nil }
    }

    /// Letters that look the same in both alphabets, as (Latin, Cyrillic).
    private static let lookAlikes: [(Character, Character)] = [
        ("a", "а"), ("c", "с"), ("e", "е"), ("i", "і"), ("o", "о"), ("p", "р"), ("x", "х"), ("y", "у"),
        ("A", "А"), ("B", "В"), ("C", "С"), ("E", "Е"), ("H", "Н"), ("I", "І"), ("K", "К"), ("M", "М"),
        ("O", "О"), ("P", "Р"), ("T", "Т"), ("X", "Х"), ("Y", "У"),
    ]
    private static let digitsAsCyrillic: [Character: Character] = ["0": "о", "1": "і", "3": "з", "6": "б"]
    private static let digitsAsLatin: [Character: Character] = ["0": "o", "1": "l", "5": "s"]

    /// The correction to offer for a flagged `word`: the look-alike character
    /// swapped for the one the rest of the word uses (a Latin "o" in a Cyrillic
    /// word, a "0" for "о"); `nil` when no look-alike is known.
    public func suggestion(for word: String, reason: Reason) -> String? {
        let cyrillic = word.unicodeScalars.count { (0x400 ... 0x52F).contains($0.value) }
        let latin = word.unicodeScalars.count { $0.properties.isAlphabetic && $0.value < 0x250 }
        // The script with more letters is taken for the word's own; a tie
        // goes to Cyrillic, the document's main alphabet.
        let toCyrillic = cyrillic >= latin
        let fixed = String(word.map { character -> Character in
            if reason == .digitInsideWord {
                return (toCyrillic ? Self.digitsAsCyrillic : Self.digitsAsLatin)[character] ?? character
            }
            let pair = Self.lookAlikes.first { toCyrillic ? $0.0 == character : $0.1 == character }
            return pair.map { toCyrillic ? $0.1 : $0.0 } ?? character
        })
        return fixed != word && !(reason == .digitInsideWord && fixed.contains(where: \.isNumber)) ? fixed : nil
    }

    private static let apostrophes: Set<Character> = ["'", "’", "ʼ"]

    private func reason(for word: Substring) -> Reason? {
        var hasLatin = false, hasCyrillic = false
        for scalar in word.unicodeScalars {
            switch scalar.value {
            case 0x41 ... 0x5A, 0x61 ... 0x7A, 0xC0 ... 0x24F: hasLatin = true
            case 0x400 ... 0x52F: hasCyrillic = true
            default: break
            }
        }
        if hasLatin, hasCyrillic {
            return .mixedScript
        }
        guard let firstLetter = word.firstIndex(where: \.isLetter),
              let lastLetter = word.lastIndex(where: \.isLetter)
        else { return nil }
        return word[firstLetter ..< lastLetter].contains(where: \.isNumber) ? .digitInsideWord : nil
    }
}
