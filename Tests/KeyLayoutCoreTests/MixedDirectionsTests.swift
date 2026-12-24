import XCTest
@testable import KeyLayoutCore

// WND-38: one selection holding Hebrew typed in English and English typed in Hebrew.
//
// Real key positions here, unlike the a–z tables in KeyLayoutCoreTests: the comma key types ת
// and the slash comes from Q, and both matter to where one stretch ends and the next begins.

private let usKeys = Array("qwertyuiopasdfghjkl;'zxcvbnm,./")
private let heKeys = Array("/׳קראטוןםפשדגכעיחלךף,זסבהנמצתץ.")

private func table(_ id: String, _ language: String, _ keys: [Character], capitals: Bool) -> LayoutTable {
    var entries: [(KeyStroke, Character)] = []
    for (index, key) in keys.enumerated() {
        entries.append((KeyStroke(keyCode: UInt16(index)), key))
        if capitals, key.isLetter {
            entries.append((KeyStroke(keyCode: UInt16(index), shift: true), Character(key.uppercased())))
        }
    }
    return LayoutTable(id: id, localizedName: id, languageCode: language, entries: entries)
}

private let us = table("test.US", "en", usKeys, capitals: true)
// Shift types nothing on the letter keys, as on the macOS Hebrew layout.
private let he = table("test.HE", "he", heKeys, capitals: false)

private struct Dictionary: WordValidator {
    var english: Set<String> = ["screen", "hoot", "shoot", "hello", "world", "team", "steam",
                                "support", "start", "tart", "do", "quit", "ink", "link", "pink"]
    var hebrew: Set<String> = ["זאת", "שגיאה", "משולבת", "שלום", "עולם", "גם"]
    var pairs: Set<String> = ["screen shoot"]

    func isValidWord(_ word: String, language: String) -> Bool {
        (language == "en" ? english : hebrew).contains(word.lowercased())
    }

    func prefers(_ candidate: String, over word: String, near neighbor: String, language: String) -> Bool {
        pairs.contains("\(neighbor) \(candidate)".lowercased())
    }
}

final class MixedDirectionsTests: XCTestCase {
    private let detector = LayoutDetector(validator: Dictionary())
    private let layouts = [us, he]

    private func fix(_ text: String, active: LayoutTable = us) -> String? {
        detector.bestConversion(of: text, layouts: layouts, currentLayoutID: active.id)?.converted
    }

    /// The text from the report.
    func testReportedText() {
        let decision = detector.decide(of: "zt, adhtv naukc, ברקקמ יםםא", layouts: layouts, currentLayoutID: us.id)
        XCTAssertEqual(decision.candidate?.converted, "זאת שגיאה משולבת Screen Shoot")
        XCTAssertEqual(decision.reason, .mixed)
        XCTAssertEqual(decision.bestScore, 1.0, accuracy: 0.0001)
    }

    func testEitherOrderAndActiveLayout() {
        for active in [us, he] {
            XCTAssertEqual(fix("יקךךם guko", active: active), "hello עולם")
            XCTAssertEqual(fix("akuo ׳םרךג", active: active), "שלום world")
        }
    }

    /// The layout to switch to is the one for the end of the text, where typing continues.
    func testTargetIsTheLastConvertedStretch() {
        XCTAssertEqual(detector.bestConversion(of: "akuo יקךךם", layouts: layouts)?.target.id, us.id)
        XCTAssertEqual(detector.bestConversion(of: "יקךךם akuo", layouts: layouts)?.target.id, he.id)
    }

    func testMoreThanTwoStretchesAndLineBreaks() {
        XCTAssertEqual(fix("akuo יקךךם\nguko יקךךם"), "שלום hello\nעולם hello")
    }

    /// "/" is Q on the Hebrew keyboard, so it belongs to the word after the space.
    func testPunctuationThatOpensAWordStaysWithIt() {
        XCTAssertEqual(fix("akuo /וןא"), "שלום quit")
    }

    /// גם is right as it stands, though its keys also spell "do".
    func testCorrectShortWordIsKept() {
        XCTAssertEqual(fix("akuo גם"), "שלום גם")
    }

    /// A correct stretch beside a wrong one is left alone, as before.
    func testOnlyTheWrongStretchChanges() {
        XCTAssertEqual(fix("שלום guko"), "שלום עולם")
    }

    // MARK: - Capitals the source layout can't type

    func testDroppedCapitalIsRestoredWithoutMixedText() {
        XCTAssertEqual(fix("ברקקמ", active: he), "Screen")
        XCTAssertEqual(fix("ברקקמ יםםא", active: he), "Screen Shoot")
    }

    /// "team" is a word, and nothing says it was meant to be "Steam".
    func testRealWordIsKeptWithoutContext() {
        XCTAssertEqual(fix("ופפםרא אקשצ", active: he), "Support team")
    }

    /// With no repaired word beside it, a real word is never extended.
    func testRealWordAloneIsKept() {
        XCTAssertEqual(fix("יםםא", active: he), "hoot")
    }

    /// Two letters fit, so neither is guessed.
    func testAmbiguousCapitalIsNotGuessed() {
        let validator = Dictionary(english: ["link", "pink"], hebrew: [])
        XCTAssertEqual(LostCapitals.restore(in: "ink", from: he, to: us, validator: validator), "ink")
    }

    func testLayoutThatTypesCapitalsLosesNone() {
        let german = table("test.DE", "de", usKeys, capitals: true)
        XCTAssertEqual(LostCapitals.restore(in: "creen", from: german, to: us, validator: Dictionary()), "creen")
    }
}
