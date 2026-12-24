// WordValidator: abstracts "is this a real word in language X?" so Core stays free of
// any platform spell-checker. macOS injects an NSSpellChecker-backed impl; a future
// Windows build would inject a Windows-spellcheck or Hunspell-backed one.

public protocol WordValidator {
    /// True if `word` is a recognized word in `language` (BCP-47, e.g. "en", "he", "de").
    func isValidWord(_ word: String, language: String) -> Bool

    /// Whether `candidate` clearly fits next to `neighbor` better than `word`, when both are real
    /// words. A platform that can't tell says no, and the word is left as it was typed.
    func prefers(_ candidate: String, over word: String, near neighbor: String, language: String) -> Bool
}

extension WordValidator {
    public func prefers(_ candidate: String, over word: String, near neighbor: String, language: String) -> Bool {
        false
    }
}
