import Foundation

public struct Run: Codable, Hashable, Identifiable, Sendable {
    public var number: Int
    /// Positions in the day's track.
    public var first: Int
    public var last: Int
    public var start: Date
    public var end: Date
    public var drop: Double
    public var length: Double
    public var topSpeed: Double
    public var movingSpeed: Double
    public var steepest: Double
    public var heartRate: Double?
    public var piste: PisteTag?

    public var id: Int { number }

    init(number: Int, segment: RunDetector.Segment, points: [TrackPoint], piste: PisteTag?) {
        let part = points[segment.first...segment.last]
        self.number = number
        first = segment.first
        last = segment.last
        start = points[segment.first].time
        end = points[segment.last].time
        drop = max(0, points[segment.first].altitude - points[segment.last].altitude)
        length = Track.length(part)
        topSpeed = Track.topSpeed(part)
        movingSpeed = Track.movingSpeed(part)
        steepest = Track.steepest(part)
        heartRate = Track.heartRate(part)
        self.piste = piste
    }
}

public struct LiftRide: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var rise: Double
    public var name: String?
}

public struct HeightPoint: Codable, Hashable, Sendable {
    public var time: Date
    public var altitude: Double

    public init(time: Date, altitude: Double) {
        self.time = time
        self.altitude = altitude
    }
}

/// A finished day. The full track is stored separately, because the season list doesn't need it.
public struct SkiDay: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var start: Date
    public var end: Date
    public var resort: String?
    public var runs: [Run]
    public var lifts: [LiftRide]
    /// Height through the day, thinned out for drawing.
    public var profile: [HeightPoint]

    public init(id: UUID = UUID(), start: Date, end: Date, resort: String?, runs: [Run], lifts: [LiftRide], profile: [HeightPoint]) {
        self.id = id
        self.start = start
        self.end = end
        self.resort = resort
        self.runs = runs
        self.lifts = lifts
        self.profile = profile
    }

    public var drop: Double { runs.reduce(0) { $0 + $1.drop } }
    public var length: Double { runs.reduce(0) { $0 + $1.length } }
    public var topSpeed: Double { runs.map(\.topSpeed).max() ?? 0 }

    static func profile(_ points: [TrackPoint], keep: [Int], count: Int = 400) -> [HeightPoint] {
        guard points.count > 1 else { return [] }
        let step = max(1, points.count / count)
        let picked = Set(stride(from: 0, to: points.count, by: step)).union(keep).union([points.count - 1])
        return picked.sorted().map { HeightPoint(time: points[$0].time, altitude: points[$0].altitude) }
    }
}

/// Everything since the first of September.
public struct Season: Hashable, Sendable {
    public var title: String
    public var days: [SkiDay]

    public var drop: Double { days.reduce(0) { $0 + $1.drop } }
    public var length: Double { days.reduce(0) { $0 + $1.length } }
    public var runs: Int { days.reduce(0) { $0 + $1.runs.count } }
    public var topSpeed: Double { days.map(\.topSpeed).max() ?? 0 }

    /// The season that contains `date`, newest day first.
    public init(containing date: Date, from all: [SkiDay], calendar: Calendar = .current) {
        func year(_ d: Date) -> Int {
            let parts = calendar.dateComponents([.year, .month], from: d)
            return parts.month! >= 9 ? parts.year! : parts.year! - 1
        }
        let y = year(date)
        title = "\(y)/" + String(format: "%02d", (y + 1) % 100)
        days = all.filter { year($0.start) == y }.sorted { $0.start > $1.start }
    }
}
