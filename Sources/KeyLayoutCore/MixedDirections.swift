// MixedDirections: fixes text that was typed in the wrong layout both ways, such as Hebrew
// typed in English followed by English typed in Hebrew. One direction for the whole selection
// can only ever fix half of it, so each stretch is judged and converted on its own.

extension LayoutDetector {
    /// The best conversion that goes both ways between two layouts, or nil when the text isn't
    /// mixed or the dictionary doesn't back a conversion in each direction. Stretches that
    /// already read at least as well as their conversion are kept as they are.
    func mixedConversion(of text: String, layouts: [LayoutTable]) -> ConversionCandidate? {
        var best: ConversionCandidate?
        for (index, first) in layouts.enumerated() {
            for second in layouts.dropFirst(index + 1) {
                guard let candidate = mixedConversion(of: text, between: first, and: second) else { continue }
                if best == nil || candidate.score > best!.score { best = candidate }
            }
        }
        return best
    }

    private func mixedConversion(
        of text: String, between first: LayoutTable, and second: LayoutTable
    ) -> ConversionCandidate? {
        guard first.languageCode != nil, second.languageCode != nil else { return nil }
        let runs = Self.runs(of: text, between: first, and: second)
        guard runs.count > 1 else { return nil }

        var output = ""
        var validTokens = 0.0
        var tokenCount = 0
        var convertedFromFirst = false
        var convertedFromSecond = false
        var last: (source: LayoutTable, target: LayoutTable)?

        for run in runs {
            let source = run.isFirst ? first : second
            let target = run.isFirst ? second : first
            let tokens = Self.wordTokens(run.text)
            let original = validRatio(tokens, language: source.languageCode!)
            let converted = LostCapitals.restore(
                in: LayoutMapper.remap(run.text, from: source, to: target),
                from: source, to: target, validator: validator
            )
            let score = validRatio(Self.wordTokens(converted), language: target.languageCode!)

            // Strictly better, unlike the whole-text rule: a short word that is real both ways
            // is more likely right as it stands when the rest of the text is what's wrong.
            let convert = score >= threshold && score > original
            output += convert ? converted : run.text
            validTokens += (convert ? score : original) * Double(tokens.count)
            tokenCount += tokens.count
            if convert {
                if run.isFirst { convertedFromFirst = true } else { convertedFromSecond = true }
                last = (source, target)
            }
        }

        guard convertedFromFirst, convertedFromSecond, let last, tokenCount > 0 else { return nil }
        // The last converted stretch is where the user is typing, so its layout is the one to
        // report (and to switch to, when that option is on).
        return ConversionCandidate(
            source: last.source, target: last.target, converted: output,
            score: validTokens / Double(tokenCount)
        )
    }

    /// Split `text` wherever its letters change from one layout's to the other's. Letters both
    /// layouts can type don't start a new stretch. The split falls after the last space, so a
    /// punctuation character that opens a word stays with it ("/" is Q on a Hebrew keyboard).
    private static func runs(
        of text: String, between first: LayoutTable, and second: LayoutTable
    ) -> [(text: String, isFirst: Bool)] {
        var runs: [(text: String, isFirst: Bool)] = []
        var current = ""
        var side: Bool?
        for character in text {
            if character.isLetter {
                let inFirst = first.reverse[character] != nil
                let inSecond = second.reverse[character] != nil
                if inFirst != inSecond {
                    if let known = side, known != inFirst {
                        var carried = ""
                        if let space = current.lastIndex(where: \.isWhitespace) {
                            let next = current.index(after: space)
                            if !current[next...].contains(where: \.isLetter) {
                                carried = String(current[next...])
                                current = String(current[..<next])
                            }
                        }
                        runs.append((current, known))
                        current = carried
                    }
                    side = inFirst
                }
            }
            current.append(character)
        }
        if let side { runs.append((current, side)) }
        return runs
    }
}
