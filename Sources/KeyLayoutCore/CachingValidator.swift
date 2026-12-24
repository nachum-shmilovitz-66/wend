// CachingValidator: remembers dictionary answers for as long as one detector lives. Every
// layout pair asks about the same words again, and the system spell checkers are slow enough
// (a round trip to another process on macOS) for that to show on a long selection.

final class CachingValidator: WordValidator {
    private let wrapped: WordValidator
    private var answers: [String: [String: Bool]] = [:]

    init(_ wrapped: WordValidator) { self.wrapped = wrapped }

    func isValidWord(_ word: String, language: String) -> Bool {
        if let known = answers[language]?[word] { return known }
        let answer = wrapped.isValidWord(word, language: language)
        answers[language, default: [:]][word] = answer
        return answer
    }

    func prefers(_ candidate: String, over word: String, near neighbor: String, language: String) -> Bool {
        wrapped.prefers(candidate, over: word, near: neighbor, language: language)
    }
}
