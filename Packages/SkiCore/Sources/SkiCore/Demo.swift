import Foundation

/// A made-up resort and a simulated day, used by the tests, previews and screenshots.
public enum Demo {
    static let origin = Coordinate(47.05, 11.45)
    static let top = 2210.0, mid = 1640.0, base = 1180.0

    /// Drawn on a 390 by 640 sheet, 6 meters to the unit.
    private static func place(_ x: Double, _ y: Double) -> Coordinate {
        origin.moved(east: (x - 205) * 6, north: (380 - y) * 6)
    }

    private typealias P = (Double, Double)

    private static func curve(_ start: P, _ parts: [(P, P, P)]) -> [Coordinate] {
        var line = [place(start.0, start.1)]
        var a = start
        for (b, c, d) in parts {
            for step in 1...24 {
                let t = Double(step) / 24, u = 1 - t
                func mix(_ k: (P) -> Double) -> Double {
                    u * u * u * k(a) + 3 * u * u * t * k(b) + 3 * u * t * t * k(c) + t * t * t * k(d)
                }
                line.append(place(mix { $0.0 }, mix { $0.1 }))
            }
            a = d
        }
        return line
    }

    public static let area: SkiArea = {
        func piste(_ id: Int, _ name: String, _ difficulty: PisteDifficulty, _ line: [Coordinate]) -> Piste {
            Piste(id: id, tag: PisteTag(ref: "\(id)", name: name, difficulty: difficulty), line: line)!
        }
        let pistes = [
            piste(1, "Talabfahrt", .intermediate, curve((205, 150), [((90, 160), (40, 260), (60, 360)), ((80, 460), (90, 520), (185, 570))])),
            piste(4, "Panorama", .easy, curve((205, 150), [((330, 160), (385, 240), (340, 300)), ((295, 360), (270, 350), (240, 380))])),
            piste(9, "Kar", .advanced, curve((205, 150), [((150, 190), (140, 240), (165, 290)), ((190, 340), (200, 360), (240, 380))])),
            piste(2, "Waldweg", .easy, curve((240, 380), [((330, 410), (340, 470), (290, 505)), ((240, 540), (215, 545), (185, 570))])),
            piste(7, "Nordhang", .intermediate, curve((205, 150), [((260, 190), (230, 230), (268, 270)), ((306, 310), (262, 340), (240, 380))]))
        ]
        let lifts = [
            Lift(id: 101, name: "Talbahn", line: [place(185, 570), place(240, 380)])!,
            Lift(id: 102, name: "Nordbahn", line: [place(240, 380), place(205, 150)])!
        ]
        let bounds = Bounds(pistes.flatMap(\.line))!
        return SkiArea(name: "Weissjoch", bounds: bounds, pistes: pistes, lifts: lifts, fetched: Date(timeIntervalSince1970: 0))
    }()

    private enum Leg {
        case lift(Int, from: Double, to: Double)
        case piste(Int, from: Double, to: Double, top: Double)
    }

    /// Minutes after midnight, and what starts then.
    private static let plan: [(Double, Leg)] = [
        (544, .lift(101, from: base, to: mid)), (555, .lift(102, from: mid, to: top)),
        (566, .piste(4, from: top, to: mid, top: 48)), (580, .lift(102, from: mid, to: top)),
        (591, .piste(7, from: top, to: mid, top: 67)), (600, .lift(102, from: mid, to: top)),
        (611, .piste(7, from: top, to: mid, top: 71)), (619, .piste(2, from: mid, to: base, top: 44)),
        (634, .lift(101, from: base, to: mid)), (645, .lift(102, from: mid, to: top)),
        (700, .piste(9, from: top, to: mid, top: 63)), (712, .lift(102, from: mid, to: top)),
        (725, .piste(7, from: top, to: mid, top: 74)), (790, .lift(102, from: mid, to: top)),
        (802, .piste(4, from: top, to: mid, top: 52)), (816, .lift(102, from: mid, to: top)),
        (830, .piste(1, from: top, to: base, top: 69))
    ]

    /// The day's points. `day` is any moment on the wanted date. `until` cuts it short, in minutes after midnight.
    public static func points(on day: Date, until: Double = 1440, calendar: Calendar = .current) -> [TrackPoint] {
        let midnight = calendar.startOfDay(for: day)
        let shape: [Double] = [0.15, 0.4, 0.62, 0.76, 0.84, 0.87, 0.9, 0.95, 0.98, 1, 0.99, 0.93, 0.86, 0.78, 0.72, 0.69, 0.77, 0.83, 0.88, 0.92, 0.89, 0.8, 0.62, 0.3]
        var out: [TrackPoint] = []
        func add(_ seconds: Double, _ c: Coordinate, _ altitude: Double, _ speed: Double, _ heart: Double) {
            guard seconds <= until * 60 else { return }
            out.append(TrackPoint(time: midnight.addingTimeInterval(seconds), coordinate: c, altitude: altitude, speed: speed, heartRate: heart))
        }
        for (index, (minute, leg)) in plan.enumerated() {
            var clock = minute * 60
            var place: Coordinate
            var height: Double
            switch leg {
            case let .lift(id, from, to):
                let line = area.lifts.first { $0.id == id }!.line
                let length = Polyline.length(line)
                let duration = 480.0
                for step in 0...240 {
                    let u = Double(step) / 240
                    add(clock, point(along: line, at: u * length).place, from + (to - from) * u, length / duration, 96)
                    clock += 2
                }
                place = line.last!
                height = to
            case let .piste(id, from, to, top):
                let line = area.pistes.first { $0.id == id }!.line
                let length = Polyline.length(line)
                var travelled = 0.0
                while travelled < length {
                    let u = travelled / length
                    let spot = u * Double(shape.count - 1)
                    let k = Int(spot)
                    let speed = top / 3.6 * (shape[k] + (shape[min(k + 1, shape.count - 1)] - shape[k]) * (spot - Double(k)))
                    let here = point(along: line, at: travelled)
                    let swing = 9 * sin(travelled / 14)
                    let c = here.place.moved(east: -here.north * swing, north: here.east * swing)
                    add(clock, c, from - (from - to) * (u + 0.06 * sin(2 * .pi * u)), speed, 118 + 30 * u)
                    travelled += speed
                    clock += 1
                }
                place = line.last!
                height = to
            }
            // Stand still until the next leg.
            let next = index + 1 < plan.count ? plan[index + 1].0 * 60 : clock + 120
            while clock < next {
                add(clock, place, height, 0, 88)
                clock += 5
            }
        }
        return out
    }

    private static func point(along line: [Coordinate], at distance: Double) -> (place: Coordinate, east: Double, north: Double) {
        var left = distance
        for (a, b) in zip(line, line.dropFirst()) {
            let d = a.offset(to: b)
            let length = (d.x * d.x + d.y * d.y).squareRoot()
            if left <= length, length > 0 {
                let t = left / length
                return (a.moved(east: d.x * t, north: d.y * t), d.x / length, d.y / length)
            }
            left -= length
        }
        return (line.last!, 0, -1)
    }

    /// An engine that has already seen the day up to `until`.
    public static func engine(on day: Date, until: Double = 1440) -> SkiEngine {
        let track = points(on: day, until: until)
        let engine = SkiEngine(started: track.first?.time ?? day, area: area)
        track.forEach(engine.add)
        return engine
    }

    /// A finished day with its track.
    public static func day(on date: Date) -> (day: SkiDay, track: [TrackPoint]) {
        let engine = Self.engine(on: date)
        return (engine.finish()!, engine.points)
    }
}
