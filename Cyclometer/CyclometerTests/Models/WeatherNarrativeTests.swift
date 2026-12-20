import Foundation
import Testing
@testable import Cyclometer

/// The facts and the rules around the weather paragraph on S15 and S20 (#651): what the app puts
/// into words before the model sees it, and what the model's answer must not contain.
@Suite("WeatherNarrative")
struct WeatherNarrativeTests {

    private static let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// One sample every `minutes`, at the given temperatures, humidities and conditions.
    private static func samples(
        _ celsius: [Double],
        humidity: Double = 0.5,
        windMPS: Double = 4,
        conditions: [WeatherCondition?]? = nil,
        minutes: Double = 10
    ) -> [RideWeatherSample] {
        celsius.enumerated().map { index, temperature in
            RideWeatherSample(
                date: start.addingTimeInterval(Double(index) * minutes * 60),
                temperatureCelsius: temperature, humidity: humidity,
                windSpeedMPS: windMPS, windFromDegrees: 0,
                condition: conditions.map { $0[index] } ?? .cloudy
            )
        }
    }

    private static func sky(_ conditions: [WeatherCondition?]) -> String? {
        WeatherNarrativeInput.sky(samples(Array(repeating: 15, count: conditions.count), conditions: conditions))
    }

    // MARK: Input

    @Test("no samples, nothing to describe")
    func noSamples() {
        #expect(WeatherNarrativeInput(summary: RideWeatherSummary(samples: [], exposure: nil), tense: .recorded) == nil)
    }

    @Test("the facts in order: sky, feel, wind")
    func factsInOrder() throws {
        let input = try #require(WeatherNarrativeInput(
            summary: RideWeatherSummary(samples: Self.samples([14, 15, 16]), exposure: .shares(headwind: 60, crosswind: 30, tailwind: 10)),
            tense: .recorded
        ))
        #expect(input.facts == [
            .init(name: "Sky", text: "cloudy throughout"),
            .init(name: "Air", text: "mild throughout"),
            .init(name: "Wind", text: "moderate, mostly a headwind"),
        ])
    }

    @Test("with no sky named, no sky fact: two sentences, not an invented one")
    func noSkyFact() throws {
        let input = try #require(WeatherNarrativeInput(
            summary: RideWeatherSummary(samples: Self.samples([15], conditions: [nil]), exposure: nil), tense: .recorded
        ))
        #expect(input.facts.map(\.name) == ["Air", "Wind"])
    }

    @Test("the prompt says which ride, in which tense, and holds no figures", arguments: [
        (WeatherNarrativeInput.Tense.recorded, """
            The weather on a finished ride, in order. Write one sentence per fact, in the past tense.
            - Sky: clear skies, then rain late on.
            - Air: cool, turning mild, and humid.
            - Wind: light, a mix of crosswind and headwind.
            """),
        (.forecast, """
            The weather for a ride starting now on a route, in order. Write one sentence per fact, about what the ride will be like.
            - Sky: clear skies, then rain late on.
            - Air: cool, turning mild, and humid.
            - Wind: light, a mix of crosswind and headwind.
            """),
    ])
    func prompt(_ tense: WeatherNarrativeInput.Tense, _ expected: String) throws {
        let samples = Self.samples([10, 12, 14], humidity: 0.8, windMPS: 2, conditions: [.clear, .clear, .rain])
        let input = try #require(WeatherNarrativeInput(
            summary: RideWeatherSummary(samples: samples, exposure: .shares(headwind: 40, crosswind: 49, tailwind: 11)),
            tense: tense
        ))
        #expect(input.prompt == expected)
        #expect(input.prompt.rangeOfCharacter(from: .decimalDigits) == nil)
    }

    // MARK: Sky

    @Test("a sky is placed where it began in the ride's time", arguments: [
        ([.cloudy, .cloudy, .cloudy, .cloudy] as [WeatherCondition?], "cloudy throughout"),
        ([.clear, .clear, .rain, .rain, .rain], "clear skies, then rain midway"),
        ([.clear, .rain, .rain, .rain, .rain], "clear skies, then rain early on"),
        // A sample naming no sky is skipped, not a change.
        ([.partlyCloudy, nil, .partlyCloudy, .drizzle], "partly cloudy, then drizzle late on"),
        ([.cloudy, .rain, .rain, .heavyRain, .heavyRain, .heavyRain], "cloudy, then rain early on, then heavy rain midway"),
    ])
    func skyRuns(_ conditions: [WeatherCondition?], _ expected: String) {
        #expect(Self.sky(conditions) == expected)
    }

    @Test("a sky that keeps changing is changeable, the most common first")
    func changeableSky() {
        #expect(Self.sky([.clear, .partlyCloudy, .clear, .partlyCloudy, .clear, .rain])
                == "changeable: mostly clear skies, with some partly cloudy and rain")
    }

    @Test("no sample naming a sky, no sky")
    func noSky() {
        #expect(Self.sky([nil, nil]) == nil)
    }

    // MARK: Feel

    @Test("temperature bands, each edge belonging to the warmer", arguments: [
        (4.9, TemperatureFeel.cold), (5, .cool), (11.9, .cool), (12, .mild), (19.9, .mild), (20, .warm), (26.9, .warm), (27, .hot),
    ])
    func temperatureBands(_ celsius: Double, _ feel: TemperatureFeel) {
        #expect(TemperatureFeel(celsius: celsius) == feel)
    }

    @Test("how it felt: a trend of three degrees or more, else the spread", arguments: [
        (10.0, 15.0, 10.0, 15.0, "cool, turning mild"),
        (15.0, 21.0, 15.0, 21.0, "mild, turning warm"),
        (10.0, 14.0, 14.0, 10.0, "mild, turning cool"),
        (13.0, 17.0, 13.0, 17.0, "mild, getting warmer"),
        (2.0, 4.0, 4.0, 1.0, "cold, getting cooler"),
        (14.0, 22.0, 22.0, 14.0, "warm, turning mild"),
        // A warmer or colder middle than either end: the spread, not the trend.
        (10.0, 22.0, 10.0, 13.0, "between cool and warm"),
        (3.0, 15.0, 15.0, 11.0, "between cold and mild"),
        (13.0, 24.0, 13.0, 17.0, "between mild and warm"),
        (14.0, 16.0, 16.0, 14.0, "mild throughout"),
        // Up and back down: no trend first to last, so the spread.
        (10.0, 14.0, 10.0, 11.0, "between cool and mild"),
    ])
    func feel(_ low: Double, _ high: Double, _ first: Double, _ last: Double, _ expected: String) {
        #expect(WeatherNarrativeInput.feel(low: low, high: high, first: first, last: last, humidity: 0.5) == expected)
    }

    @Test("the air is named only when dry or humid", arguments: [
        (0.34, "mild throughout, and dry"), (0.35, "mild throughout"), (0.69, "mild throughout"), (0.7, "mild throughout, and humid"),
    ])
    func air(_ humidity: Double, _ expected: String) {
        #expect(WeatherNarrativeInput.feel(low: 15, high: 15, first: 15, last: 15, humidity: humidity) == expected)
    }

    // MARK: Wind

    @Test("wind strength, on the mean of the samples", arguments: [
        (0.4, WindStrength.calm), (0.5, .light), (3.3, .light), (3.4, .moderate), (7.9, .moderate), (8, .strong),
    ])
    func windStrength(_ mps: Double, _ strength: WindStrength) {
        #expect(WindStrength(mps: mps) == strength)
    }

    @Test("the wind's strength, then how it met the rider", arguments: [
        (5.0, RideWindExposure?.some(.shares(headwind: 50, crosswind: 30, tailwind: 20)), "moderate, mostly a headwind"),
        (5.0, .some(.shares(headwind: 10, crosswind: 20, tailwind: 70)), "moderate, mostly a tailwind"),
        (9.0, .some(.shares(headwind: 5, crosswind: 90, tailwind: 5)), "strong, mostly a crosswind"),
        (2.0, .some(.shares(headwind: 40, crosswind: 35, tailwind: 25)), "light, a mix of headwind, crosswind and tailwind"),
        // A share under 15 % isn't worth naming in a mix; a tie keeps into, across, with.
        (2.0, .some(.shares(headwind: 45, crosswind: 45, tailwind: 10)), "light, a mix of headwind and crosswind"),
        (2.0, .some(.shares(headwind: 10, crosswind: 45, tailwind: 45)), "light, a mix of crosswind and tailwind"),
        // Two halves, as an out-and-back along the wind gives: a mix, not "mostly" the first.
        (5.0, .some(.shares(headwind: 50, crosswind: 0, tailwind: 50)), "moderate, a mix of headwind and tailwind"),
        (0.2, .some(.calm), "calm"),
        // Calm on average, but some samples had a direction: light, not calm.
        (0.3, .some(.shares(headwind: 100, crosswind: 0, tailwind: 0)), "light, mostly a headwind"),
        // No moving track, or S20 before the wind lands: strength alone.
        (5.0, nil, "moderate"),
    ])
    func wind(_ mps: Double, _ exposure: RideWindExposure?, _ expected: String) {
        #expect(WeatherNarrativeInput.wind(meanMPS: mps, exposure: exposure) == expected)
    }

    // MARK: Answer

    @Test("one sentence per fact, tidied into one paragraph")
    func paragraph() {
        #expect(WeatherNarrative.paragraph(["it stayed grey .", "Mild all the way", "The wind was in your face!"], factCount: 3)
                == "It stayed grey. Mild all the way. The wind was in your face!")
        #expect(WeatherNarrative.paragraph(["It stayed grey.", "Mild all the way."], factCount: 3) == nil)
    }

    @Test("text quoting a figure or a weather unit is rejected, so it can't contradict the rows beside it",
          arguments: [
            "It was 18 degrees.",
            "A mild eighteen degrees.",
            "Cool at 12°C.",
            "A few degrees warmer by the end.",
            "Nearly fifty Fahrenheit.",
            "Around ten Celsius.",
            "A fifteen mph headwind.",
            "Gusting to twenty km/h.",
            "A wind of a few m/s.",
            "A breeze of ten knots.",
            "Humidity near ninety percent.",
            "Humidity near ninety per cent.",
            "Humid at 80%.",
          ])
    func figuresAreRejected(_ text: String) {
        #expect(WeatherNarrative.paragraph([text, "It was humid."], factCount: 2) == nil)
        #expect(OnDeviceNarrative.validated(text, maximumLength: WeatherNarrative.maximumLength) == nil)
    }

    @Test("ordinary weather words are kept",
          arguments: ["It felt decent, and mild.", "The wind dropped midway.", "Mostly a headwind, so it was hard going.",
                      "A cool start, warming as you went.", "I'm glad the rain held off."])
    func wordsAreKept(_ text: String) {
        #expect(OnDeviceNarrative.validated(text, maximumLength: WeatherNarrative.maximumLength) == text)
    }

    @Test("a paragraph past the length cap is rejected")
    func overlongIsRejected() {
        let sentence = String(repeating: "a", count: WeatherNarrative.maximumLength / 2)
        #expect(WeatherNarrative.paragraph([sentence, sentence, sentence], factCount: 3) == nil)
    }
}
