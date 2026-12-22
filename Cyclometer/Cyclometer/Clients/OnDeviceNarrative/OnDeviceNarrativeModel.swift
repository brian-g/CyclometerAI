import Foundation
import FoundationModels

/// The on-device model (`FoundationModels`) as the narrative clients ask it: S20's route paragraph
/// (#203, `RouteNarrativeClient`) and the weather paragraphs on S15 and S20 (#651,
/// `WeatherNarrativeClient`). Nothing leaves the device (PRD §12, Privacy).
enum OnDeviceNarrativeModel {
    /// False where the model cannot run: a device without Apple Intelligence, Apple Intelligence
    /// turned off, or the model not downloaded yet.
    static var isAvailable: Bool {
        guard case .available = SystemLanguageModel.default.availability else { return false }
        return true
    }

    /// Exactly `count` sentences, one per fact in `prompt`, for `OnDeviceNarrative.paragraph` to
    /// tidy and check. `name` and `sentenceDescription` are the answer's schema, worded per caller:
    /// the model reads them as part of the prompt.
    ///
    /// A fresh session per call: a transcript carried over would let one answer's facts leak into
    /// the next. Default sampling, not greedy: a rejected answer is asked for again later, and
    /// greedy would give the same rejected answer every time.
    static func sentences(
        instructions: String, prompt: String, count: Int, name: String, sentenceDescription: String
    ) async throws -> [String] {
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(
            to: prompt,
            schema: try schema(name: name, sentenceDescription: sentenceDescription, sentenceCount: count)
        )
        return try response.content.value([String].self, forProperty: "sentences")
    }

    /// The model's answer: exactly one sentence per fact. Built per call rather than declared
    /// `@Generable`, whose `.count` is fixed at compile time: allowed one to five, the model wrote
    /// five sentences about a route with one section and padded them with what it does not say
    /// (#203). Structure only, never an enum to classify into: the app has already classified.
    private static func schema(name: String, sentenceDescription: String, sentenceCount: Int) throws -> GenerationSchema {
        let root = DynamicGenerationSchema(
            name: name,
            properties: [DynamicGenerationSchema.Property(
                name: "sentences",
                description: sentenceDescription,
                schema: DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(type: String.self),
                                                minimumElements: sentenceCount, maximumElements: sentenceCount)
            )]
        )
        return try GenerationSchema(root: root, dependencies: [])
    }
}
