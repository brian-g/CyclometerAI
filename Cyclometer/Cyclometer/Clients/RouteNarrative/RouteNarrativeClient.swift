import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.routes)

/// TCA dependency for the on-device language model (`FoundationModels`), which writes S20's route
/// paragraph from a computed `RouteNarrativeInput` (#203). Nothing leaves the device (PRD §12,
/// Privacy).
struct RouteNarrativeClient: Sendable {
    /// False where the model cannot run: a device without Apple Intelligence, Apple Intelligence
    /// turned off, or the model not downloaded yet. S20 then shows its Summary as it always has.
    var isAvailable: @Sendable () -> Bool
    /// A paragraph that has passed `RouteNarrative.validated`. Throws when the model fails or its
    /// answer is rejected, so nothing that breaks the rules is ever stored.
    var narrate: @Sendable (RouteNarrativeInput) async throws -> String
}

enum RouteNarrativeError: Error, Equatable {
    /// The model answered, but with figures, units or a run-on paragraph.
    case rejected
    /// The inert test and preview value's answer: no model was asked.
    case unavailable
}

extension RouteNarrativeClient: DependencyKey {
    static let liveValue = RouteNarrativeClient(
        isAvailable: { OnDeviceNarrativeModel.isAvailable },
        narrate: { input in
            let sentences = try await OnDeviceNarrativeModel.sentences(
                instructions: RouteNarrative.instructions,
                prompt: input.prompt,
                count: input.sections.count,
                name: "RouteNarrative",
                sentenceDescription: "One complete sentence per section, in riding order, each starting with a capital letter and ending with a full stop."
            )
            guard let text = RouteNarrative.paragraph(sentences) else {
                logger.error("route narrative rejected: \(sentences.joined(separator: " | "), privacy: .private)")
                throw RouteNarrativeError.rejected
            }
            logger.notice("route narrative generated, \(text.count, privacy: .public) characters")
            return text
        }
    )

    /// Behaves like a device without Apple Intelligence, so no existing suite sees a new action
    /// and every snapshot stays deterministic.
    static let testValue: RouteNarrativeClient = RouteNarrativeClient(
        isAvailable: { false },
        narrate: { _ in throw RouteNarrativeError.unavailable }
    )
    static let previewValue: RouteNarrativeClient = testValue
}

extension DependencyValues {
    var routeNarrativeClient: RouteNarrativeClient {
        get { self[RouteNarrativeClient.self] }
        set { self[RouteNarrativeClient.self] = newValue }
    }
}
