#if DEBUG && targetEnvironment(simulator)
import ComposableArchitecture
import Foundation

extension Replay {
    /// Puts the screen up with the actions a tap would send, and says when it is ready to capture.
    @MainActor
    func drive(_ store: StoreOf<AppFeature>) {
        Task { @MainActor in
            do {
                try await play(store)
            } catch {
                fatalError("The replay failed: \(error)")
            }
        }
    }

    @MainActor
    private func play(_ store: StoreOf<AppFeature>) async throws {
        if screen.isRiding {
            try await wait { store.activeRide?.recordingState == .active }
        } else {
            try await wait { store.hasCheckedForResumableRide }
        }
        // Every sensor connects first, so a slow launch misses none of the replay.
        try await Task.sleep(for: .seconds(2))
        switch screen {
        case .dashboard1: break
        case .dashboard2: store.send(.activeRide(.dashboardPageChanged(1)))
        case .addWidget:
            store.send(.activeRide(.dashboardPageChanged(1)))
            store.send(.activeRide(.dashboardLongPressed))
            store.send(.activeRide(.addWidgetTapped))
        case .startSheet: store.send(.intent(.openStartSheet))
        case .rideDetail: store.send(.intent(.openRide(Self.finishedRideId)))
        case .routeDetail:
            @Dependency(\.persistenceClient) var persistenceClient
            guard let route = try await persistenceClient.fetchRoutes().first else { return }
            store.send(.intent(.openRoute(route.id)))
        }
        // About as fast as real time. Each step waits for the main actor, so the ride keeps up.
        while !clock.isFinished {
            try await Task.sleep(for: .milliseconds(50))
            clock.advance(by: .milliseconds(50))
        }
        // What the last second set off, landing.
        try await Task.sleep(for: .seconds(1))
        try report(store).write(to: readyFile ?? URL(filePath: "/dev/null"), atomically: readyFile != nil, encoding: .utf8)
    }

    @MainActor
    private func wait(until condition: @MainActor () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(50)) }
    }

    /// The numbers on screen, for comparing one run with another.
    @MainActor
    private func report(_ store: StoreOf<AppFeature>) -> String {
        guard let ride = store.activeRide else { return "screen \(screen.rawValue)\n" }
        let targets = ride.radarTargets.map { "\(Int($0.rangeMetres.rounded()))m" }.joined(separator: " ")
        return """
            screen \(screen.rawValue)
            moment \(moment.rawValue)
            elapsed \(ride.elapsedSeconds)
            distance \(ride.distanceMeters)
            speed \(ride.speedMPS) avg \(ride.averageSpeedMPS) max \(ride.maxSpeedMPS)
            heartRate \(ride.heartRate.heartRateBPM) zone \(ride.heartRate.hrZone)
            zoneSeconds \(ride.heartRate.hrZoneSeconds.map(String.init).joined(separator: " "))
            cadence \(ride.cadence.cadenceRPM ?? -1)
            altitude \(ride.altitude ?? -1) ascent \(ride.elevation.ascentMeters)
            remaining \(ride.navigation.remainingDistanceMeters ?? -1)
            passes \(ride.vehiclePassCount ?? -1)
            radar \(targets)
            charts \(ride.speedWatermark.count) \(ride.hrWatermark.count) \(ride.cadenceWatermark.count) \(ride.altitudeWatermark.count)

            """
    }
}
#endif
