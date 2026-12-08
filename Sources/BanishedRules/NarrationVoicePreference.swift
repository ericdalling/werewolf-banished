import Foundation

/// Selects an installed high-quality English voice for the game's English cues.
/// A nil result preserves the platform's existing default speech.
enum NarrationVoicePreference {
    enum Quality: Int {
        case basic, enhanced, premium
    }

    struct Candidate {
        let identifier: String
        let language: String
        let quality: Quality

        var normalizedLanguage: String {
            language.lowercased().replacingOccurrences(of: "_", with: "-")
        }
    }

    static func preferredIndex(in voices: [Candidate]) -> Int? {
        voices.indices.filter { index in
            let voice = voices[index]
            let language = voice.normalizedLanguage
            return voice.quality != .basic && (language == "en" || language.hasPrefix("en-"))
        }
        .min { left, right in
            let a = voices[left]
            let b = voices[right]
            if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
            let aUS = a.normalizedLanguage == "en-us"
            let bUS = b.normalizedLanguage == "en-us"
            if aUS != bUS { return aUS }
            return a.identifier < b.identifier
        }
    }
}
