import Foundation

/// Measurements over a stretch of points.
public enum Track {
    /// Length in meters. Moves shorter than `step` are ignored, so standing still adds nothing.
    public static func length(_ points: ArraySlice<TrackPoint>, step: Double = 5) -> Double {
        guard var anchor = points.first?.coordinate else { return 0 }
        var total = 0.0
        for p in points {
            let moved = anchor.distance(to: p.coordinate)
            if moved >= step {
                total += moved
                anchor = p.coordinate
            }
        }
        return total
    }

    /// Highest speed, using the middle of every three readings so a single GPS jump can't set a record.
    public static func topSpeed(_ points: ArraySlice<TrackPoint>) -> Double {
        let speeds = points.lazy.filter { $0.accuracy <= 25 && $0.speed >= 0 && $0.speed < 70 }.map(\.speed)
        var top = 0.0
        var a = 0.0, b = 0.0
        for c in speeds {
            top = max(top, max(min(a, b), min(max(a, b), c)))
            a = b
            b = c
        }
        return top
    }

    /// Average speed while moving, so chairlift queues and photo stops don't count.
    public static func movingSpeed(_ points: ArraySlice<TrackPoint>) -> Double {
        var distance = 0.0, time = 0.0
        for (a, b) in zip(points, points.dropFirst()) where b.speed > 1 {
            let dt = b.time.timeIntervalSince(a.time)
            guard dt < 30 else { continue }
            distance += b.speed * dt
            time += dt
        }
        return time > 0 ? distance / time : 0
    }

    /// Slope in degrees at the end of the stretch, measured over the last 30 meters or more. Downhill is positive.
    public static func slope(_ points: ArraySlice<TrackPoint>, over reach: Double = 30) -> Double {
        guard let end = points.last else { return 0 }
        var travelled = 0.0
        var previous = end
        for p in points.reversed().dropFirst() {
            travelled += p.coordinate.distance(to: previous.coordinate)
            previous = p
            if travelled >= reach {
                return atan2(p.altitude - end.altitude, travelled) * 180 / .pi
            }
            if end.time.timeIntervalSince(p.time) > 30 { break }
        }
        return 0
    }

    public static func steepest(_ points: ArraySlice<TrackPoint>) -> Double {
        var top = 0.0
        for i in points.indices where i > points.startIndex {
            let from = max(points.startIndex, i - 40)
            top = max(top, slope(points[from...i], over: 50))
        }
        return min(top, 60)
    }

    public static func heartRate(_ points: ArraySlice<TrackPoint>) -> Double? {
        let rates = points.compactMap(\.heartRate)
        return rates.isEmpty ? nil : rates.reduce(0, +) / Double(rates.count)
    }
}
