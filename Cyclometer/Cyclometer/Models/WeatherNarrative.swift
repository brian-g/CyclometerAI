import Foundation

/// What the weather paragraph is written from (#651): S15's weather for the ride it had, or S20's
/// for a ride starting now. The same `RideWeatherSummary` the rows beside it are drawn from, put
/// into words by the app before the model sees it, as the route paragraph is (#203): **the model
/// narrates; it does not classify.** Each fact is one sentence, since the model keeps about one
/// fact per sentence (#203).
struct WeatherNarrativeInput: Sendable, Equatable {
    var tense: Tense
    /// In the order the model writes them: the sky, if any sample named one, then how warm and how
    /// humid, then the wind.
    var facts: [Fact]

    enum Tense: Sendable, Equatable {
        /// S15: the weather a finished ride had.
        case recorded
        /// S20: the weather a ride starting now would have.
        case forecast
    }

    /// Labelled as the model should open its sentence: it echoes a label, so "Warmth" came back as
    /// "The warmth was mild", where "Air" reads "The air was mild".
    struct Fact: Sendable, Equatable {
        var name: String
        var text: String
    }

    /// Nil with no samples: S15 and S20 show no rows to describe then.
    init?(summary: RideWeatherSummary, tense: Tense) {
        let samples = summary.samples.sorted { $0.date < $1.date }
        guard let first = samples.first, let last = samples.last else { return nil }
        self.tense = tense
        var facts: [Fact] = []
        if let sky = Self.sky(samples) {
            facts.append(Fact(name: "Sky", text: sky))
        }
        let celsius = samples.map(\.temperatureCelsius)
        let meanHumidity = samples.map(\.humidity).reduce(0, +) / Double(samples.count)
        facts.append(Fact(name: "Air", text: Self.feel(
            low: celsius.min()!, high: celsius.max()!,
            first: first.temperatureCelsius, last: last.temperatureCelsius,
            humidity: meanHumidity
        )))
        let meanWind = samples.map(\.windSpeedMPS).reduce(0, +) / Double(samples.count)
        facts.append(Fact(name: "Wind", text: Self.wind(meanMPS: meanWind, exposure: summary.exposure)))
        self.facts = facts
    }

    init(tense: Tense, facts: [Fact]) {
        self.tense = tense
        self.facts = facts
    }

    /// The facts as the model reads them. Words only: nothing here can be quoted as a figure.
    var prompt: String {
        let header = switch tense {
        case .recorded: "The weather on a finished ride, in order. Write one sentence per fact, in the past tense."
        case .forecast: "The weather for a ride starting now on a route, in order. Write one sentence per fact, about what the ride will be like."
        }
        return ([header] + facts.map { "- \($0.name): \($0.text)." }).joined(separator: "\n")
    }

    // MARK: - Sky

    /// More changes of sky than this read as changeable rather than as a sequence: samples come
    /// about every ten minutes, and a sky flicking between clear and partly cloudy would otherwise
    /// be a list of every flick.
    static let maximumSkyRuns = 3

    /// "clear skies throughout", "cloudy, then rain midway", "changeable: mostly partly cloudy, with
    /// some rain". Nil when no sample named a sky.
    static func sky(_ samples: [RideWeatherSample]) -> String? {
        let named = samples.compactMap { sample in sample.condition.map { (date: sample.date, condition: $0) } }
        guard let start = named.first?.date, let end = named.last?.date else { return nil }
        var runs: [(fraction: Double, condition: WeatherCondition)] = []
        for (date, condition) in named where runs.last?.condition != condition {
            let span = end.timeIntervalSince(start)
            runs.append((span > 0 ? date.timeIntervalSince(start) / span : 0, condition))
        }
        if runs.count == 1 {
            return "\(runs[0].condition.narrativeLabel) throughout"
        }
        if runs.count > maximumSkyRuns {
            let counts = Dictionary(named.map { ($0.condition, 1) }, uniquingKeysWith: +)
            // Most common first; a tie keeps the order they first appeared in.
            var order: [WeatherCondition] = []
            for (_, condition) in named where !order.contains(condition) { order.append(condition) }
            let ranked = order.enumerated().sorted {
                (counts[$0.element]!, -$0.offset) > (counts[$1.element]!, -$1.offset)
            }.map(\.element)
            return "changeable: mostly \(ranked[0].narrativeLabel), with some "
                + list(ranked.dropFirst().map(\.narrativeLabel))
        }
        return runs.enumerated().map { index, run in
            index == 0 ? run.condition.narrativeLabel : "\(run.condition.narrativeLabel) \(positionWord(run.fraction))"
        }.joined(separator: ", then ")
    }

    /// Where in the ride's time something began, coarse enough to stay true in words.
    private static func positionWord(_ fraction: Double) -> String {
        switch fraction {
        case ..<(1.0 / 3): "early on"
        case ..<(2.0 / 3): "midway"
        default: "late on"
        }
    }

    // MARK: - Feel

    /// A change from the first sample to the last at least this big is a trend worth a word.
    static let trendCelsius = 3.0

    /// "mild throughout", "cool, turning mild, and humid", "cold, getting warmer", "between cool and mild".
    /// A trend is told only when the ride's low and high sit in its start and end bands; a warmer
    /// or colder middle reads as the spread, so the words never hide what the rows show (#651).
    static func feel(low: Double, high: Double, first: Double, last: Double, humidity: Double) -> String {
        let firstFeel = TemperatureFeel(celsius: first)
        let lastFeel = TemperatureFeel(celsius: last)
        let lowFeel = TemperatureFeel(celsius: low)
        let highFeel = TemperatureFeel(celsius: high)
        var text: String
        if last - first >= trendCelsius, lowFeel == firstFeel, highFeel == lastFeel {
            text = trend(from: firstFeel, to: lastFeel, sameBand: "getting warmer")
        } else if first - last >= trendCelsius, highFeel == firstFeel, lowFeel == lastFeel {
            text = trend(from: firstFeel, to: lastFeel, sameBand: "getting cooler")
        } else {
            text = lowFeel == highFeel ? "\(highFeel.label) throughout" : "between \(lowFeel.label) and \(highFeel.label)"
        }
        if let air = AirFeel(humidity: humidity) {
            text += ", and \(air.label)"
        }
        return text
    }

    /// "cool, turning mild"; within one band, "cold, getting warmer": "warming to warm" and
    /// "cold and warming" both read as nonsense.
    private static func trend(from start: TemperatureFeel, to end: TemperatureFeel, sameBand: String) -> String {
        start == end ? "\(start.label), \(sameBand)" : "\(start.label), turning \(end.label)"
    }

    // MARK: - Wind

    /// "calm", "moderate, mostly a headwind", "light, a mix of crosswind and tailwind", or the
    /// strength alone with no exposure (a ride with no moving track, or S20 before the wind lands).
    static func wind(meanMPS: Double, exposure: RideWindExposure?) -> String {
        var strength = WindStrength(mps: meanMPS)
        switch exposure {
        case .calm:
            return WindStrength.calm.label
        case let .shares(headwind, crosswind, tailwind):
            // Some samples were strong enough to have a direction, so not calm overall.
            if strength == .calm { strength = .light }
            let shares = [("headwind", headwind), ("crosswind", crosswind), ("tailwind", tailwind)]
            let direction: String
            // Half or more, and the only such share: an out-and-back's 50/50 is a mix, not
            // mostly whichever comes first.
            let halves = shares.filter { $0.1 * 2 >= 100 }
            if halves.count == 1, let main = halves.first {
                direction = "mostly a \(main.0)"
            } else {
                // Largest first; a tie keeps into, across, with.
                let notable = shares.enumerated()
                    .filter { $0.element.1 >= notableSharePercent }
                    .sorted { ($0.element.1, -$0.offset) > ($1.element.1, -$1.offset) }
                    .map(\.element.0)
                direction = "a mix of " + list(notable)
            }
            return "\(strength.label), \(direction)"
        case nil:
            return strength.label
        }
    }

    /// A share of the wind at or above this is worth naming in a mix.
    static let notableSharePercent = 15

    private static func list(_ words: [String]) -> String {
        words.count < 2 ? words.joined() : words.dropLast().joined(separator: ", ") + " and " + words.last!
    }
}

/// How warm, in words. Edges belong to the warmer band.
enum TemperatureFeel: Sendable, Equatable {
    case cold, cool, mild, warm, hot

    init(celsius: Double) {
        switch celsius {
        case ..<5: self = .cold
        case ..<12: self = .cool
        case ..<20: self = .mild
        case ..<27: self = .warm
        default: self = .hot
        }
    }

    var label: String {
        switch self {
        case .cold: "cold"
        case .cool: "cool"
        case .mild: "mild"
        case .warm: "warm"
        case .hot: "hot"
        }
    }
}

/// How humid, in words, only when it's worth a word: nil in between.
enum AirFeel: Sendable, Equatable {
    case dry, humid

    /// `humidity` is relative, 0…1.
    init?(humidity: Double) {
        switch humidity {
        case ..<0.35: self = .dry
        case 0.7...: self = .humid
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .dry: "dry"
        case .humid: "humid"
        }
    }
}

/// How strong a wind, in words: Beaufort's light breeze and below is light, up to a moderate
/// breeze is moderate, and anything stronger is strong.
enum WindStrength: Sendable, Equatable {
    case calm, light, moderate, strong

    init(mps: Double) {
        switch mps {
        case ..<RideWindExposure.calmMPS: self = .calm
        case ..<3.4: self = .light
        case ..<8: self = .moderate
        default: self = .strong
        }
    }

    var label: String {
        switch self {
        case .calm: "calm"
        case .light: "light"
        case .moderate: "moderate"
        case .strong: "strong"
        }
    }
}

private extension WeatherCondition {
    var narrativeLabel: String {
        switch self {
        case .clear: "clear skies"
        case .partlyCloudy: "partly cloudy"
        case .cloudy: "cloudy"
        case .foggy: "fog"
        case .drizzle: "drizzle"
        case .rain: "rain"
        case .heavyRain: "heavy rain"
        case .snow: "snow"
        case .thunderstorm: "thunderstorms"
        }
    }
}

enum WeatherNarrative {

    /// The sky, the feel and the wind; two with no sky named.
    static let sentenceCount = 2...3

    /// Three short sentences. Past this, the paragraph is rejected rather than shown or stored.
    static let maximumLength = 400

    /// Tuned against the on-device model (#651). Asked not to repeat the facts word for word, as
    /// the route paragraph is, it swapped them for vaguer words that changed them: rain late on
    /// became "clouds arrived late", drizzle became mist, and it added trees. Shown examples
    /// ("rain stays rain"), it echoed them. Keeping the facts' own words gives plainer sentences
    /// that stay true, which is the point of the paragraph sitting beside the figures.
    static func instructions(_ tense: WeatherNarrativeInput.Tense) -> String {
        let task = switch tense {
        case .recorded: "You tell a cyclist what the weather was like on a ride they have finished, in the past tense."
        case .forecast: "You tell a cyclist what the weather will be like on a ride they could start now, in the future tense."
        }
        return task + " " + """
            Write one short, natural sentence for each fact, the way a riding friend would put it, \
            speaking to the rider as you, never we or us. Keep every part of each fact, including how \
            it changed over the ride, and keep its weather words, such as cloudy, rain, mild, humid or \
            headwind; never swap one kind of weather for another, or make it stronger or weaker. Say \
            only what the facts say: no scenery, places, roads, times of day or other weather. Don't add \
            effects the facts don't give, such as how the wind pushes or how heavy the air feels. A \
            headwind is riding into the wind, a crosswind blows across you, and a tailwind is the wind \
            at your back. The app shows every figure beside your text, so never write a number, a \
            digit, a temperature, a speed, a percentage or a unit of measure. Write in English.
            """
    }

    /// The model's sentences as S15 and S20 show them, or nil when they break the rules
    /// (`OnDeviceNarrative.paragraph`).
    static func paragraph(_ sentences: [String], factCount: Int) -> String? {
        guard sentences.count == factCount else { return nil }
        return OnDeviceNarrative.paragraph(sentences, sentenceCount: sentenceCount, maximumLength: maximumLength)
    }
}
