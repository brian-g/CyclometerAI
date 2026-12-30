#if DEBUG && targetEnvironment(simulator)
import Foundation
import Synchronization

/// The replay's time (#655): held at the moment's start, moved on in small steps by the driver, and
/// stopped for good after `playing`.
///
/// Held first because a launch takes a different time on each run, and the ride's ticks must not
/// count it. Moved by the main actor rather than by real time so that a busy Mac slows the ride
/// instead of making it skip: a stall would otherwise bring two of the ride's ticks at once, and the
/// second records nothing (#582). Stopped after, so a capture taken any time later shows the same
/// numbers. A sleep past the end never returns, which is what stops the ride's one-second tick and
/// every watchdog.
final class ReplayClock: Clock, Sendable {
    typealias Instant = ContinuousClock.Instant

    /// The ride's wall-clock time when the replay starts.
    let startDate: Date
    let playing: Duration
    private let origin = ContinuousClock.now
    private let played = Mutex(Duration.zero)

    init(startDate: Date, playing: Duration) {
        self.startDate = startDate
        self.playing = playing
    }

    /// When the replay stops.
    var endDate: Date { startDate.addingTimeInterval(playing / .seconds(1)) }

    /// Moves time on, as far as the end.
    func advance(by step: Duration) {
        played.withLock { $0 = min($0 + step, playing) }
    }

    /// How far into the replay it is, 0 through `playing`.
    var elapsed: Duration { played.withLock { $0 } }
    var isFinished: Bool { elapsed >= playing }
    var now: Instant { origin.advanced(by: elapsed) }
    var minimumResolution: Duration { ContinuousClock().minimumResolution }
    var date: Date { startDate.addingTimeInterval(elapsed / .seconds(1)) }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let offset = origin.duration(to: deadline)
        guard offset <= playing else {
            while true { try await Task.sleep(for: .seconds(3600)) }
        }
        while elapsed < offset { try await Task.sleep(for: .milliseconds(5)) }
    }

    /// A stream giving each value at its offset, then staying open, as a connected sensor's does.
    func stream<Value: Sendable>(_ events: [(offset: Duration, value: Value)]) -> AsyncStream<Value> {
        AsyncStream { continuation in
            let task = Task {
                for event in events {
                    try await self.sleep(until: self.origin.advanced(by: event.offset), tolerance: nil)
                    continuation.yield(event.value)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
