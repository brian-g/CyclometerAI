import Foundation

/// Google's encoded polyline format, which Strava uses for a route's `map.summary_polyline`
/// (#634). Five decimal places; no elevation.
enum EncodedPolyline {
    /// The coordinates `encoded` holds, or an empty array when it's malformed: a thumbnail that
    /// can't be drawn shows the placeholder, which is all a bad line costs.
    static func decode(_ encoded: String) -> [RouteCoordinate] {
        let bytes = Array(encoded.utf8)
        var index = 0
        var latitude = 0
        var longitude = 0
        var coordinates: [RouteCoordinate] = []

        func nextValue() -> Int? {
            var result = 0
            var shift = 0
            while index < bytes.count {
                let byte = Int(bytes[index]) - 63
                index += 1
                guard byte >= 0, shift < 32 else { return nil }
                result |= (byte & 0x1F) << shift
                shift += 5
                if byte < 0x20 {
                    return (result & 1) != 0 ? ~(result >> 1) : result >> 1
                }
            }
            return nil
        }

        while index < bytes.count {
            guard let dLat = nextValue(), let dLon = nextValue() else { return [] }
            latitude += dLat
            longitude += dLon
            coordinates.append(RouteCoordinate(
                latitude: Double(latitude) / 1e5, longitude: Double(longitude) / 1e5, elevationMeters: nil
            ))
        }
        return coordinates
    }
}
