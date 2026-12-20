import Foundation

/// The rules every paragraph from the on-device model is held to: S20's route paragraph (#203) and
/// the weather paragraphs on S15 and S20 (#651). The model writes one sentence per fact the app
/// already worked out; the app tidies them, joins them, and refuses any paragraph that quotes a
/// figure or a unit, so the words can never contradict the numbers shown beside them, or go stale
/// when the rider changes the S12 unit picker.
enum OnDeviceNarrative {

    /// The model's sentences as one paragraph, or nil when they break the rules: not
    /// `sentenceCount` of them, an empty one, or a paragraph that fails `validated`. Each is
    /// tidied first: the model leaves a space before its full stops, and sometimes no full stop.
    static func paragraph(_ sentences: [String], sentenceCount: ClosedRange<Int>, maximumLength: Int) -> String? {
        guard sentenceCount.contains(sentences.count) else { return nil }
        let tidied = sentences.map { sentence -> String in
            var text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            while let last = text.last, last == " " || last == "." { text.removeLast() }
            guard let first = text.first else { return "" }
            let ending = text.last == "!" || text.last == "?" ? "" : "."
            return first.uppercased() + text.dropFirst() + ending
        }
        guard !tidied.contains("") else { return nil }
        return validated(tidied.joined(separator: " "), maximumLength: maximumLength)
    }

    /// `text` when it has no digit, no percent or degree sign and no unit of distance,
    /// temperature or speed as a whole word, and fits `maximumLength`. Nil otherwise.
    static func validated(_ text: String, maximumLength: Int) -> String? {
        guard !text.isEmpty,
              text.count <= maximumLength,
              text.rangeOfCharacter(from: .decimalDigits) == nil,
              !text.contains("%"),
              !text.contains("°"),
              !text.contains("º"),
              // A unit as a whole word: distance (#203), then temperature, speed and humidity
              // (#651). Not after an apostrophe, so "I'm" is not read as metres. "km/h" and "m/s"
              // are caught by their first word.
              text.firstMatch(of: #/(?i)(?:^|[^'’\w])(km|kms|kilomet(er|re)s?|mi|miles?|m|met(er|re)s?|ft|foot|feet|degrees?|celsius|centigrade|fahrenheit|mph|kph|kmh|knots?|kts|percent|per cent)\b/#) == nil
        else { return nil }
        return text
    }
}
