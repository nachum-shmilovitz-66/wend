// LostCapitals: puts back capital letters the source layout could not type.
//
// On the macOS Hebrew layout, Shift with most letter keys types nothing at all. "Screen" typed
// there comes out as "ברקקמ": the S never reached the document, so mapping the keys back can
// only give "creen". The dictionary is the one place left to recover it from.

enum LostCapitals {
    /// Shorter words have too many one-letter extensions to say which capital was dropped.
    private static let minimumWordLength = 3

    /// `text` (already converted from `source` to `target`) with dropped capitals restored.
    ///
    /// A word that isn't in the dictionary gets a capital when exactly one of the lost letters
    /// makes it a word. A word that is already real ("hoot") is only touched next to one that
    /// was repaired, and only if the validator says the longer word fits that neighbour better.
    static func restore(
        in text: String, from source: LayoutTable, to target: LayoutTable, validator: WordValidator
    ) -> String {
        guard let language = target.languageCode else { return text }
        let lost = Set(target.forward.compactMap { stroke, character -> Character? in
            guard stroke.shift, !stroke.option, character.isUppercase,
                  source.forward[stroke] == nil else { return nil }
            return character
        })
        guard !lost.isEmpty else { return text }

        var pieces = split(text)
        let words = pieces.indices.filter { pieces[$0].isWord }

        /// The word with its capital back, or nil when none or more than one letter fits.
        func extended(_ word: String) -> String? {
            guard word.count >= minimumWordLength, word.first?.isLowercase == true else { return nil }
            var match: String?
            for letter in lost {
                let candidate = String(letter) + word
                guard validator.isValidWord(candidate, language: language) else { continue }
                if match != nil { return nil }
                match = candidate
            }
            return match
        }

        var repaired: Set<Int> = []
        for (position, index) in words.enumerated() {
            let word = pieces[index].text
            guard !validator.isValidWord(word, language: language),
                  let candidate = extended(word) else { continue }
            pieces[index].text = candidate
            repaired.insert(position)
        }

        for position in repaired.sorted() {
            let neighbor = pieces[words[position]].text
            for next in [position - 1, position + 1] where words.indices.contains(next) && !repaired.contains(next) {
                let word = pieces[words[next]].text
                guard let candidate = extended(word),
                      validator.prefers(candidate, over: word, near: neighbor, language: language)
                else { continue }
                pieces[words[next]].text = candidate
            }
        }
        return pieces.map(\.text).joined()
    }

    /// Alternating runs of letters and everything else; joining them gives the text back.
    private static func split(_ text: String) -> [(text: String, isWord: Bool)] {
        var pieces: [(text: String, isWord: Bool)] = []
        for character in text {
            if let last = pieces.last, last.isWord == character.isLetter {
                pieces[pieces.count - 1].text.append(character)
            } else {
                pieces.append((String(character), character.isLetter))
            }
        }
        return pieces
    }
}
