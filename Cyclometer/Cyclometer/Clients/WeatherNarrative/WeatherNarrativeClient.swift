import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride". The route
// narrative's category (#203), so both on-device paragraphs log in one place.
private let logger = Logger.cyclometer(.routes)

/// TCA dependency for the on-device model, which writes the weather paragraph on S15 and S20 from
/// a computed `WeatherNarrativeInput` (#651). Nothing leaves the device (PRD §12, Privacy).
struct WeatherNarrativeClient: Sendable {
    /// False where the model cannot run: the Weather sections then show as they always have.
    var isAvailable: @Sendable () -> Bool
    /// A paragraph that has passed `WeatherNarrative.paragraph`. Throws when the model fails or its
    /// answer is rejected, so nothing that breaks the rules is ever shown or stored.
    var narrate: @Sendable (WeatherNarrativeInput) async throws -> String
}

enum WeatherNarrativeError: Error, Equatable {
    /// The model answered, but with figures, units or a run-on paragraph.
    case rejected
    /// The inert test and preview value's answer: no model was asked.
    case unavailable
}

extension WeatherNarrativeClient: DependencyKey {
    static let liveValue = WeatherNarrativeClient(
        isAvailable: { OnDeviceNarrativeModel.isAvailable },
        narrate: { input in
            let sentences = try await OnDeviceNarrativeModel.sentences(
                instructions: WeatherNarrative.instructions(input.tense),
                prompt: input.prompt,
                count: input.facts.count,
                name: "WeatherNarrative",
                sentenceDescription: "One complete sentence per fact, in the order given, each starting with a capital letter and ending with a full stop."
            )
            guard let text = WeatherNarrative.paragraph(sentences, factCount: input.facts.count) else {
                logger.error("weather narrative rejected: \(sentences.joined(separator: " | "), privacy: .private)")
                throw WeatherNarrativeError.rejected
            }
            logger.notice("weather narrative generated, \(text.count, privacy: .public) characters")
            return text
        }
    )

    /// Behaves like a device without Apple Intelligence, so no existing suite sees a new action
    /// and every snapshot stays deterministic.
    static let testValue: WeatherNarrativeClient = WeatherNarrativeClient(
        isAvailable: { false },
        narrate: { _ in throw WeatherNarrativeError.unavailable }
    )
    static let previewValue: WeatherNarrativeClient = testValue
}

extension DependencyValues {
    var weatherNarrativeClient: WeatherNarrativeClient {
        get { self[WeatherNarrativeClient.self] }
        set { self[WeatherNarrativeClient.self] = newValue }
    }
}
