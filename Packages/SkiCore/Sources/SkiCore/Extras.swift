import Foundation

/// When the last lift leaves, and how early to warn.
public struct LastLift: Codable, Hashable, Sendable {
    public var hour = 16
    public var minute = 0
    public var warns = true
    public var warnMinutes = 30

    public init() {}

    public func time(on day: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    public func warning(on day: Date, calendar: Calendar = .current) -> Date {
        time(on: day, calendar: calendar).addingTimeInterval(-Double(warnMinutes) * 60)
    }
}

/// When the skis were last waxed and sharpened.
public struct SkiCare: Codable, Hashable, Sendable {
    public var waxed: Date?
    public var edged: Date?
    public var remindAfter = 5

    public init() {}

    /// Ski days since the job was done, not counting that day itself.
    public static func skiDays(since date: Date?, in days: [SkiDay], calendar: Calendar = .current) -> Int? {
        guard let date else { return nil }
        let after = calendar.startOfDay(for: date).addingTimeInterval(86_400)
        return Set(days.filter { $0.start >= after }.map { calendar.startOfDay(for: $0.start) }).count
    }
}

/// Turns meters and seconds into what the reader expects.
public struct Units: Hashable, Sendable {
    public var metric: Bool

    public init(metric: Bool) { self.metric = metric }

    public static let current = Units(metric: Locale.current.measurementSystem != .us && Locale.current.measurementSystem != .uk)

    public var speedUnit: String { metric ? "km/h" : "mph" }
    public var heightUnit: String { metric ? "m" : "ft" }
    public var lengthUnit: String { metric ? "km" : "mi" }

    public func speed(_ metersPerSecond: Double) -> Int { Int((metersPerSecond * (metric ? 3.6 : 2.236_936)).rounded()) }
    public func height(_ meters: Double) -> Int { Int((meters * (metric ? 1 : 3.280_84)).rounded()) }
    public func length(_ meters: Double) -> Double { meters / (metric ? 1000 : 1609.344) }

    public func speedText(_ v: Double) -> String { "\(speed(v)) \(speedUnit)" }
    public func heightText(_ v: Double) -> String { "\(height(v).formatted()) \(heightUnit)" }
    /// For short distances, rounded to what matters when looking for someone.
    public func distanceText(_ meters: Double) -> String {
        let short = metric ? meters : meters * 3.280_84
        guard short < 995 else { return lengthText(meters) }
        return "\(Int((short / 10).rounded()) * 10) \(heightUnit)"
    }
    public func lengthText(_ v: Double) -> String { "\(length(v).formatted(.number.precision(.fractionLength(1)))) \(lengthUnit)" }
}

/// Apps that were installed with a free Apple ID stop opening after 7 days.
public enum InstallPermit {
    /// When this app stops opening. Nil in the simulator and for apps from TestFlight or the App Store.
    public static func expiry(of app: Bundle = .main) -> Date? {
        guard let url = app.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return expiry(in: data)
    }

    /// The file is a property list inside a signature.
    static func expiry(in file: Data) -> Date? {
        guard let start = file.range(of: Data("<?xml".utf8)),
              let end = file.range(of: Data("</plist>".utf8), in: start.lowerBound..<file.endIndex) else { return nil }
        let list = try? PropertyListSerialization.propertyList(from: Data(file[start.lowerBound..<end.upperBound]), format: nil)
        return (list as? [String: Any])?["ExpirationDate"] as? Date
    }
}

/// Writes a day as a GPX file, which nearly every map and sport app can open.
public enum GPX {
    public static func file(name: String, points: [TrackPoint]) -> String {
        let clock = ISO8601DateFormatter()
        func escaped(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Ski Tracker" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>\(escaped(name))</name><trkseg>

        """
        for p in points {
            let lat = String(format: "%.6f", p.coordinate.latitude)
            let lon = String(format: "%.6f", p.coordinate.longitude)
            let ele = String(format: "%.1f", p.altitude)
            out += "<trkpt lat=\"\(lat)\" lon=\"\(lon)\"><ele>\(ele)</ele><time>\(clock.string(from: p.time))</time></trkpt>\n"
        }
        return out + "</trkseg></trk>\n</gpx>\n"
    }
}
