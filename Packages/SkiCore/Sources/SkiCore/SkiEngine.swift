import Foundation

/// What is happening right now. Small enough to send between phone and watch every few seconds.
public struct LiveState: Codable, Hashable, Sendable {
    public struct Attempt: Codable, Hashable, Sendable {
        public var number: Int
        public var topSpeed: Double
        public init(number: Int, topSpeed: Double) {
            self.number = number
            self.topSpeed = topSpeed
        }
    }

    public var phase = RunDetector.Phase.waiting
    public var started: Date
    public var updated: Date
    public var resort: String?
    public var place: Coordinate?
    public var altitude: Double?

    // The current run or lift.
    public var speed = 0.0
    public var slope = 0.0
    public var drop = 0.0
    public var length = 0.0
    public var top = 0.0
    public var piste: PisteTag?
    public var runNumber = 1
    public var lift: String?
    public var minutesToTop: Int?
    public var heartRate: Double?

    // Finished runs today.
    public var runs = 0
    public var totalDrop = 0.0
    public var totalLength = 0.0
    public var totalTop = 0.0
    public var lastRun: Run?
    /// Every time the last run's piste was skied today, oldest first.
    public var attempts: [Attempt] = []

    public init(started: Date) {
        self.started = started
        updated = started
    }

    /// True when the last run beat every earlier one on the same piste.
    public var lastRunIsFastest: Bool {
        guard attempts.count > 1, let last = attempts.last else { return false }
        return attempts.dropLast().allSatisfy { $0.topSpeed < last.topSpeed }
    }
}

/// Turns points into runs, lifts and live numbers. Feed it one point at a time.
public final class SkiEngine {
    public private(set) var points: [TrackPoint] = []
    public private(set) var live: LiveState
    public private(set) var runs: [Run] = []
    public var area: SkiArea? { didSet { live.resort = area?.name } }

    private var detector = RunDetector()
    private var known: [RunDetector.Segment] = []
    private var pisteAt: [PisteTag?] = []
    private var liftAlong: [(time: Date, along: Double, id: Int)] = []

    public init(started: Date, area: SkiArea? = nil) {
        live = LiveState(started: started)
        self.area = area
        live.resort = area?.name
    }

    public func add(_ point: TrackPoint) {
        if keep(point) { refresh() }
    }

    /// Adds a saved track at once. Live numbers are only worked out for its last two minutes, which keeps it fast.
    public func replay(_ track: [TrackPoint]) {
        guard let end = track.last?.time else { return }
        for point in track where keep(point) {
            if end.timeIntervalSince(point.time) < 120 { refresh() }
        }
    }

    /// Returns false for a point that is too inaccurate or out of order.
    private func keep(_ point: TrackPoint) -> Bool {
        guard point.accuracy >= 0, point.accuracy <= 50 else { return false }
        if let last = points.last, point.time <= last.time { return false }
        points.append(point)
        // Standing at a junction says nothing about which piste is being skied.
        pisteAt.append(point.speed > 1 ? area?.piste(at: point.coordinate)?.tag : nil)
        detector.advance(points)
        if detector.segments != known { rebuild() }
        return true
    }

    /// Closes the day. Returns nil when no run was found.
    public func finish() -> SkiDay? {
        detector.finish(points)
        rebuild()
        guard let first = points.first, let last = points.last, !runs.isEmpty else { return nil }
        let lifts = known.filter { $0.kind == .lift }.map { s in
            LiftRide(
                start: points[s.first].time,
                end: points[s.last].time,
                rise: points[s.last].altitude - points[s.first].altitude,
                name: area?.lift(at: points[(s.first + s.last) / 2].coordinate)?.name
            )
        }
        return SkiDay(
            start: first.time, end: last.time, resort: area?.name, runs: runs, lifts: lifts,
            profile: SkiDay.profile(points, keep: known.flatMap { [$0.first, $0.last] })
        )
    }

    private func rebuild() {
        known = detector.segments
        let old = Dictionary(runs.map { ($0.first, $0) }, uniquingKeysWith: { a, _ in a })
        runs = []
        for s in known where s.kind == .run {
            let number = runs.count + 1
            if var same = old[s.first], same.last == s.last {
                same.number = number
                runs.append(same)
            } else {
                runs.append(Run(number: number, segment: s, points: points, piste: mostCommon(pisteAt[s.first...s.last])))
            }
        }
        live.runs = runs.count
        live.runNumber = runs.count + 1
        live.totalDrop = runs.reduce(0) { $0 + $1.drop }
        live.totalLength = runs.reduce(0) { $0 + $1.length }
        live.totalTop = runs.map(\.topSpeed).max() ?? 0
        live.lastRun = runs.last
        live.attempts = runs
            .filter { $0.piste != nil && $0.piste == runs.last?.piste }
            .map { .init(number: $0.number, topSpeed: $0.topSpeed) }
    }

    private func refresh() {
        guard let point = points.last else { return }
        let changed = live.phase != detector.phase
        live.phase = detector.phase
        live.updated = point.time
        live.place = point.coordinate
        live.altitude = point.altitude
        live.speed = max(0, point.speed)
        live.heartRate = point.heartRate ?? live.heartRate
        if changed { liftAlong = [] }

        switch detector.phase {
        case .waiting:
            clearRun()
            live.minutesToTop = nil
            live.lift = nil
        case .run:
            let part = points[detector.start...]
            live.drop = max(0, points[detector.start].altitude - point.altitude)
            live.length = Track.length(part)
            live.top = Track.topSpeed(part)
            live.slope = max(0, Track.slope(points.suffix(40)))
            // The last few seconds decide, so crossing another piste doesn't flip the screen.
            let recent = mostCommon(pisteAt[max(detector.start, pisteAt.count - 15)...])
            live.piste = recent ?? (point.speed > 1 || changed ? nil : live.piste)
            live.minutesToTop = nil
            live.lift = nil
        case .lift:
            clearRun()
            followLift(point)
        }
    }

    private func clearRun() {
        live.drop = 0
        live.length = 0
        live.top = 0
        live.slope = 0
        live.piste = nil
    }

    private func followLift(_ point: TrackPoint) {
        guard let lift = area?.lift(at: point.coordinate),
              let hit = Polyline.nearest(to: point.coordinate, on: lift.line) else { return }
        if let last = liftAlong.last, last.id != lift.id { liftAlong = [] }
        liftAlong.append((point.time, hit.along, lift.id))
        live.lift = lift.name
        // Speed over the last minute, so a short stop doesn't throw the estimate off.
        guard let from = liftAlong.last(where: { point.time.timeIntervalSince($0.time) >= 60 }) ?? liftAlong.first else { return }
        let seconds = point.time.timeIntervalSince(from.time)
        let moved = hit.along - from.along
        guard seconds >= 20, abs(moved) > 20 else { return }
        let left = moved > 0 ? Polyline.length(lift.line) - hit.along : hit.along
        live.minutesToTop = max(1, Int((left / (abs(moved) / seconds) / 60).rounded()))
    }

    private func mostCommon(_ tags: ArraySlice<PisteTag?>) -> PisteTag? {
        var counts: [PisteTag: Int] = [:]
        for case let tag? in tags { counts[tag, default: 0] += 1 }
        guard let best = counts.max(by: { $0.value < $1.value }), best.value * 5 >= tags.count else { return nil }
        return best.key
    }
}
