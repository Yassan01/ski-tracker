import Foundation

/// Splits a day into runs and lifts by watching height turn around.
///
/// It keeps the last high and low point. Dropping far enough below the high means a run began there.
/// Climbing far enough above the low means a lift began there. Stops, short climbs and dips on a lift
/// stay below those limits, so they don't cut anything in half.
public struct RunDetector: Sendable {
    public enum Phase: String, Codable, Sendable { case waiting, run, lift }
    public enum Kind: String, Codable, Sendable { case run, lift }

    public struct Segment: Hashable, Sendable {
        public var kind: Kind
        /// Positions in the array of points.
        public var first: Int
        public var last: Int
    }

    public struct Limits: Sendable {
        /// Meters down before it counts as skiing.
        public var runDrop = 15.0
        /// Meters up before it counts as a lift.
        public var liftRise = 20.0
        /// Anything smaller than this in the end is thrown away.
        public var smallest = 30.0
        /// Seconds without going up or down before it counts as a break.
        public var breakAfter: TimeInterval = 480
        /// Meters of wobble allowed when finding the exact start and end.
        public var wobble = 2.0
        public init() {}
    }

    public private(set) var phase = Phase.waiting
    /// Where the current run or lift began.
    public private(set) var start = 0
    /// Finished runs and lifts.
    public private(set) var segments: [Segment] = []

    private let limits: Limits
    private var high = 0
    private var low = 0
    private var progress = 0

    public init(limits: Limits = Limits()) {
        self.limits = limits
    }

    /// Call after adding one point to `points`.
    public mutating func advance(_ points: [TrackPoint]) {
        guard let i = points.indices.last, i > 0 else { return }
        let height = points[i].altitude
        if height > points[high].altitude { high = i }
        if height < points[low].altitude { low = i }

        switch phase {
        case .waiting:
            if points[high].altitude - height >= limits.runDrop {
                begin(.run, at: high, points, resume: false)
            } else if height - points[low].altitude >= limits.liftRise {
                begin(.lift, at: low, points, resume: false)
            }
        case .run:
            if height - points[low].altitude >= limits.liftRise {
                let kept = close(.run, at: low, points)
                begin(.lift, at: low, points, resume: !kept)
            } else {
                if height <= points[progress].altitude - 3 { progress = i }
                rest(.run, at: low, points)
            }
        case .lift:
            if points[high].altitude - height >= limits.runDrop {
                let kept = close(.lift, at: high, points)
                begin(.run, at: high, points, resume: !kept)
            } else {
                if height >= points[progress].altitude + 3 { progress = i }
                rest(.lift, at: high, points)
            }
        }
    }

    /// Closes whatever is still going. Call once at the end of the day.
    public mutating func finish(_ points: [TrackPoint]) {
        switch phase {
        case .waiting: break
        case .run: _ = close(.run, at: low, points)
        case .lift: _ = close(.lift, at: high, points)
        }
        phase = .waiting
    }

    private mutating func begin(_ kind: Kind, at turn: Int, _ points: [TrackPoint], resume: Bool) {
        let i = points.count - 1
        // Skip the wait at the top or bottom: start where the height last left the turning point.
        var from = i
        while from > turn, abs(points[from].altitude - points[turn].altitude) > limits.wobble { from -= 1 }
        start = from
        // The part in between was too small to be real, so carry on with what came before it.
        if resume, let previous = segments.last, previous.kind == kind,
           points[from].time.timeIntervalSince(points[previous.last].time) < limits.breakAfter {
            segments.removeLast()
            start = previous.first
        }
        phase = kind == .run ? .run : .lift
        high = i
        low = i
        progress = i
    }

    private mutating func rest(_ kind: Kind, at turn: Int, _ points: [TrackPoint]) {
        let i = points.count - 1
        guard points[i].time.timeIntervalSince(points[progress].time) > limits.breakAfter else { return }
        _ = close(kind, at: turn, points)
        phase = .waiting
        high = i
        low = i
    }

    /// Returns false when the segment was too small to keep.
    private mutating func close(_ kind: Kind, at turn: Int, _ points: [TrackPoint]) -> Bool {
        // Skip the queue at the end: stop where the height first reached the turning point.
        var last = turn
        while last > start, abs(points[last - 1].altitude - points[turn].altitude) <= limits.wobble { last -= 1 }
        let change = abs(points[start].altitude - points[last].altitude)
        guard last > start, change >= limits.smallest else { return false }
        let real = kind == .run && Self.isRideDown(points[start...last]) ? Kind.lift : kind
        segments.append(Segment(kind: real, first: start, last: last))
        return true
    }

    /// A gondola down is straight and steady. Nobody skis like that.
    static func isRideDown(_ points: ArraySlice<TrackPoint>) -> Bool {
        guard let first = points.first, let last = points.last, points.count > 30 else { return false }
        let length = Track.length(points, step: 25)
        guard length > 300, first.coordinate.distance(to: last.coordinate) / length > 0.97 else { return false }
        let middle = points.dropFirst(points.count / 10).dropLast(points.count / 10).map(\.speed)
        let mean = middle.reduce(0, +) / Double(middle.count)
        let variance = middle.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(middle.count)
        return mean < 13 && variance.squareRoot() < mean * 0.2
    }
}
