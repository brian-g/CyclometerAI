import ComposableArchitecture
import Foundation

/// Where `GPXExporter.generate` writes files — live resolves to the real
/// `Documents/` directory; test resolves to a fresh temp directory per access
/// (a computed `var`, not `static let` — same reasoning as `RideDataBuffer.testValue`)
/// so a caller that never configured `PersistenceClient.fetchRide` to throw
/// (e.g. `.testValue`, which always succeeds) still can't write into the real
/// on-device Documents folder.
private enum GPXDocumentsDirectoryKey: DependencyKey {
    static let liveValue: URL = .documentsDirectory
    static var testValue: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(
            "GPXExporterTests-\(UUID().uuidString)", isDirectory: true
        )
    }
}

extension DependencyValues {
    var gpxDocumentsDirectory: URL {
        get { self[GPXDocumentsDirectoryKey.self] }
        set { self[GPXDocumentsDirectoryKey.self] = newValue }
    }
}

/// Builds and writes a ride's GPX 1.1 export file (PRD §8.7, Appendix B;
/// DataModel.md §6). `buildXML` is a pure function over already-persisted data — no
/// dependencies, no I/O — so `GPXExporterTests` can exercise the schema/omission
/// rules directly against fixtures, the same shape as `VehiclePassDetector`.
enum GPXExporter {
    /// Everything a ride's GPX is built from, read back from persistence rather than the
    /// recorder's memory — a resumed ride's early points only exist on disk.
    struct Inputs: Sendable {
        var ride: RideExportMetadata
        var trackPoints: [TrackPointDTO]
        var vehiclePassEvents: [VehiclePassEventDTO]
    }

    /// Reads the ride's `Inputs`. Shared by `generate` and `rewrite`, so both files are
    /// built from the same data.
    ///
    /// The dependency is resolved here rather than held in a `static` property: a
    /// `@Dependency` snapshots the values current when it is initialized, and a `static` one
    /// is initialized once per process and then keeps that snapshot for the process's life.
    /// In tests that means the first client to reach this export is retained forever, holding
    /// its `ModelContainer` open on a store file the test then deletes (#242).
    static func fetchInputs(rideId: UUID) async throws -> Inputs {
        // A `let`, not a local `@Dependency`: the `async let`s below would send the wrapper's
        // storage, a `var`, across isolation (#728). Still read here, at call time.
        let persistenceClient = Dependency(\.persistenceClient).wrappedValue
        // fetchTrackPoints (CoreData) is independent of the other two, which both
        // route through RidePersistenceActor and so serialize against each other
        // regardless — but letting it overlap still saves latency on a long ride's
        // thousands of 1Hz rows.
        async let ride = persistenceClient.fetchRide(rideId)
        async let trackPoints = persistenceClient.fetchTrackPoints(rideId)
        async let vehiclePassEvents = persistenceClient.fetchVehiclePassEvents(rideId)
        return try await Inputs(ride: ride, trackPoints: trackPoints, vehiclePassEvents: vehiclePassEvents)
    }

    /// Builds the GPX document and atomically writes it as a new file in `Documents/Rides/`.
    static func generate(_ inputs: Inputs) throws -> URL {
        @Dependency(\.gpxDocumentsDirectory) var documentsDirectory
        return try write(xml: buildXML(inputs), rideStartedAt: inputs.ride.startedAt, documentsDirectory: documentsDirectory)
    }

    /// Rebuilds a ride's GPX and replaces its file in place, after a rename (#286). The file is
    /// found by name (#546), and written at ride end, so without this it keeps the name the ride
    /// had then.
    /// The inputs haven't changed since that export, so only the name differs. Replacing the
    /// file is the persistence actor's job, so it can't race a delete of the same ride.
    static func rewrite(rideId: UUID) async throws {
        @Dependency(\.persistenceClient) var persistenceClient
        let xml = try await buildXML(fetchInputs(rideId: rideId))
        try await persistenceClient.replaceRideGPX(rideId, Data(xml.utf8))
    }

    static func buildXML(_ inputs: Inputs) -> String {
        buildXML(ride: inputs.ride, trackPoints: inputs.trackPoints, vehiclePassEvents: inputs.vehiclePassEvents)
    }

    /// Pure — no I/O, no dependencies. Document order is `metadata` → `wpt`* → `trk`,
    /// matching the GPX 1.1 element sequence and PRD Appendix B's example.
    static func buildXML(
        ride: RideExportMetadata,
        trackPoints: [TrackPointDTO],
        vehiclePassEvents: [VehiclePassEventDTO]
    ) -> String {
        let time = timeFormatter()
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1"
             creator="Acme Ride"
             xmlns="http://www.topografix.com/GPX/1/1"
             xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2"
             xmlns:cyc="http://acmeapps.xyz/ride/xmlschemas/VehicleEvent/v1"
             xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
             xsi:schemaLocation="
               http://www.topografix.com/GPX/1/1
               http://www.topografix.com/GPX/1/1/gpx.xsd
               http://www.garmin.com/xmlschemas/TrackPointExtension/v2
               http://www.garmin.com/xmlschemas/TrackPointExtensionv2.xsd">

          <metadata>
            <name>\(filenameStem(for: ride.startedAt))</name>
            <time>\(time.string(from: ride.startedAt))</time>
          </metadata>


        """

        for event in vehiclePassEvents {
            xml += wptXML(for: event, time: time)
        }

        xml += "  <trk>\n"
        if !ride.title.isEmpty {
            xml += "    <name>\(xmlEscape(ride.title))</name>\n"
        }
        // Without a type Strava files the ride as a generic "Workout": no elevation, no
        // segments (#435). `cycling` is what Strava's own GPX exports write.
        xml += "    <type>cycling</type>\n"
        // One `<trkseg>` per continuous stretch of riding, so a pause is a break in the
        // track rather than a straight chord across it (#263). Readers that take a single
        // `<trkseg>` as continuous travel — Strava, Garmin Connect — then see the stop.
        for segment in TrackPointDTO.segments(of: trackPoints) {
            xml += "    <trkseg>\n\n"
            for point in segment {
                xml += trkptXML(for: point, time: time)
            }
            xml += "    </trkseg>\n"
        }
        xml += "  </trk>\n"
        xml += "</gpx>\n"

        return xml
    }

    /// Atomic write + filename convention (`AcmeRide_YYYY-MM-DD_HH-mm.gpx`, under
    /// `Documents/Rides/`), with numeric-suffix collision avoidance for the rare case
    /// of two rides starting in the same calendar minute. `documentsDirectory` is
    /// overridable so tests never touch the real filesystem.
    static func write(
        xml: String,
        rideStartedAt: Date,
        documentsDirectory: URL = .documentsDirectory
    ) throws -> URL {
        let folder = ridesDirectory(in: documentsDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = uniqueURL(in: folder, stem: filenameStem(for: rideStartedAt))
        try Data(xml.utf8).write(to: url, options: .atomic)
        return url
    }

    /// The folder every export is written to, and the only place a ride's export is looked for
    /// (#546): `RidePersistenceActor.exportURL(for:)` joins it to the stored file name, and the
    /// launch sweep lists it.
    static func ridesDirectory(in documentsDirectory: URL) -> URL {
        documentsDirectory.appending(component: "Rides", directoryHint: .isDirectory)
    }

    /// The unsuffixed name wins when free, preserving the documented convention for
    /// the common case. First collision gets `-1`, second `-2`, and so on.
    private static func uniqueURL(in directory: URL, stem: String) -> URL {
        var url = directory.appendingPathComponent("\(stem).gpx")
        var suffix = 1
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(stem)-\(suffix).gpx")
            suffix += 1
        }
        return url
    }

    // MARK: - Element builders

    private static func wptXML(for event: VehiclePassEventDTO, time: ISO8601DateFormatter) -> String {
        var xml = "  <wpt lat=\"\(coordinate(event.latitude))\" lon=\"\(coordinate(event.longitude))\">\n"
        xml += "    <time>\(time.string(from: event.timestamp))</time>\n"
        xml += "    <name>Vehicle Pass</name>\n"
        xml += "    <type>vehiclePass</type>\n"
        xml += "    <extensions>\n"
        xml += "      <cyc:VehiclePassEvent>\n"
        xml += "        <cyc:alertLevel>\(alertLevelString(event.alertLevelAtPass))</cyc:alertLevel>\n"
        xml += "        <cyc:riderSpeedKph>\(decimal1(event.riderSpeedKph))</cyc:riderSpeedKph>\n"
        if let estimatedPassSpeedKph = event.estimatedPassSpeedKph {
            xml += "        <cyc:estimatedPassSpeedKph>\(decimal1(estimatedPassSpeedKph))</cyc:estimatedPassSpeedKph>\n"
        }
        xml += "      </cyc:VehiclePassEvent>\n"
        xml += "    </extensions>\n"
        xml += "  </wpt>\n\n"
        return xml
    }

    private static func trkptXML(for point: TrackPointDTO, time: ISO8601DateFormatter) -> String {
        var xml = "      <trkpt lat=\"\(coordinate(point.latitude))\" lon=\"\(coordinate(point.longitude))\">\n"
        // Absent rather than a guess when CoreLocation marked the altitude invalid (#303);
        // GPX makes `<ele>` optional.
        if let altitude = point.altitudeMeters {
            xml += "        <ele>\(decimal1(altitude))</ele>\n"
        }
        xml += "        <time>\(time.string(from: point.timestamp))</time>\n"

        let hasBiometrics =
            point.heartRateBPM != nil || point.cadenceRPM != nil || point.speedMPS != nil
        // 0 is `TrackPointDTO`'s "never set" default, and CoreLocation reports a negative
        // accuracy for an invalid fix — neither is a measurement worth exporting.
        let hasAccuracy = point.horizontalAccuracyMeters > 0

        if hasBiometrics || hasAccuracy {
            xml += "        <extensions>\n"
        }
        // Metres, so *not* <hdop>: that element is dilution of precision, a unitless
        // geometry factor, and writing metres into it would be quietly wrong. A `cyc:`
        // element instead, in the namespace already declared for VehiclePassEvent (#210).
        if hasAccuracy {
            xml += "          <cyc:horizontalAccuracyMeters>"
            xml += "\(decimal1(point.horizontalAccuracyMeters))"
            xml += "</cyc:horizontalAccuracyMeters>\n"
        }
        if hasBiometrics {
            xml += "          <gpxtpx:TrackPointExtension>\n"
            if let hr = point.heartRateBPM {
                xml += "            <gpxtpx:hr>\(hr)</gpxtpx:hr>\n"
            }
            if let cad = point.cadenceRPM {
                xml += "            <gpxtpx:cad>\(cad)</gpxtpx:cad>\n"
            }
            if let speed = point.speedMPS {
                xml += "            <gpxtpx:speed>\(decimal1(speed))</gpxtpx:speed>\n"
            }
            xml += "          </gpxtpx:TrackPointExtension>\n"
        }
        if hasBiometrics || hasAccuracy {
            xml += "        </extensions>\n"
        }

        xml += "      </trkpt>\n\n"
        return xml
    }

    // MARK: - Formatting

    private static func alertLevelString(_ level: AlertLevel) -> String {
        switch level {
        case .clear: return "clear"
        case .advisory: return "advisory"
        case .caution: return "caution"
        case .danger: return "danger"
        }
    }

    private static func coordinate(_ value: Double) -> String { String(format: "%.7f", value) }
    private static func decimal1(_ value: Double) -> String { String(format: "%.1f", value) }

    private static func filenameStem(for date: Date) -> String {
        "AcmeRide_\(filenameFormatter.string(from: date))"
    }

    /// Whether `name` is one `write` could have produced: the stem, then an optional collision
    /// suffix. How the launch sweep tells the app's own exports from files the rider put in
    /// `Rides` through Files (#346). A Files duplicate (`… 2.gpx`) or a rename keeping the
    /// prefix doesn't match, and so is never swept.
    static func isExportFileName(_ name: String) -> Bool {
        name.wholeMatch(of: #/AcmeRide_\d{4}-\d{2}-\d{2}_\d{2}-\d{2}(-\d+)?\.gpx/#) != nil
    }

    /// `&` must be escaped first — escaping it after `<`/`>`/quotes would double-escape
    /// the `&` those replacements just introduced.
    private static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// Milliseconds on every `<time>` (#416). Track points are stamped on a 1 s timer tick,
    /// and jitter can put two consecutive ticks inside one whole second; whole seconds then
    /// export them with the same `<time>`, and a reader deriving speed from time deltas
    /// divides by zero. `xsd:dateTime` allows the fraction. `<metadata>` gets it too, so the
    /// document has one time format.
    ///
    /// One per document, not a shared `static`: `ISO8601DateFormatter` isn't `Sendable` (#728).
    /// Not `Date.ISO8601FormatStyle` either: that truncates to the millisecond where this
    /// rounds, and would move half of every export's `<time>`s by 1 ms.
    private static func timeFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    /// Device-local time zone — this filename is rider-facing (Files app), unlike the
    /// UTC `<time>` elements inside the document. Locale/calendar are pinned to
    /// `en_US_POSIX`/Gregorian so the literal `AcmeRide_YYYY-MM-DD_HH-mm` convention
    /// holds regardless of the device's Region/Calendar setting — an unpinned
    /// `DateFormatter` renders in whatever calendar system (Japanese, Buddhist,
    /// Islamic, Hebrew...) and digit script the device is set to.
    private static let filenameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        return formatter
    }()
}
