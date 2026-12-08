import XCTest
@testable import BanishedRules

final class NarrationVoicePreferenceTests: XCTestCase {
    func testPremiumEnglishWinsOverEnhancedAndNonEnglishIsIgnored() {
        let voices: [NarrationVoicePreference.Candidate] = [
            .init(identifier: "0", language: "fr-FR", quality: .premium),
            .init(identifier: "1", language: "en-US", quality: .enhanced),
            .init(identifier: "2", language: "en-GB", quality: .premium)
        ]
        XCTAssertEqual(NarrationVoicePreference.preferredIndex(in: voices), 2)
    }

    func testUSEnglishWinsTieAndSelectionDoesNotDependOnSystemOrdering() {
        let voices: [NarrationVoicePreference.Candidate] = [
            .init(identifier: "a", language: "en-GB", quality: .enhanced),
            .init(identifier: "c", language: "en_US", quality: .enhanced),
            .init(identifier: "b", language: "en-US", quality: .enhanced)
        ]
        XCTAssertEqual(NarrationVoicePreference.preferredIndex(in: voices), 2)
        XCTAssertEqual(NarrationVoicePreference.preferredIndex(in: Array(voices.reversed())), 0)
    }

    func testNoBetterEnglishVoiceKeepsSystemDefault() {
        XCTAssertNil(NarrationVoicePreference.preferredIndex(in: []))
        XCTAssertNil(NarrationVoicePreference.preferredIndex(in: [
            .init(identifier: "a", language: "en-US", quality: .basic),
            .init(identifier: "b", language: "es-MX", quality: .premium)
        ]))
    }
}
