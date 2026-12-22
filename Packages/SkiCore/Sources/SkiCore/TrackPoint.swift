import Foundation

/// One reading from the phone or watch, about once a second.
public struct TrackPoint: Hashable, Sendable {
    public var time: Date
    public var coordinate: Coordinate
    /// Meters above sea level.
    public var altitude: Double
    /// Meters per second.
    public var speed: Double
    /// Horizontal accuracy in meters.
    public var accuracy: Double
    public var heartRate: Double?

    public init(time: Date, coordinate: Coordinate, altitude: Double, speed: Double, accuracy: Double = 5, heartRate: Double? = nil) {
        self.time = time
        self.coordinate = coordinate
        self.altitude = altitude
        self.speed = speed
        self.accuracy = accuracy
        self.heartRate = heartRate
    }
}

/// Stored as a plain array of rounded numbers. A day is around 20,000 points, so named keys would triple the file.
extension TrackPoint: Codable {
    public init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        time = Date(timeIntervalSince1970: try values.decode(Double.self))
        coordinate = Coordinate(try values.decode(Double.self), try values.decode(Double.self))
        altitude = try values.decode(Double.self)
        speed = try values.decode(Double.self)
        accuracy = try values.decode(Double.self)
        heartRate = values.isAtEnd ? nil : try values.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        func rounded(_ value: Double, _ scale: Double) -> Double { (value * scale).rounded() / scale }
        var values = encoder.unkeyedContainer()
        try values.encode(rounded(time.timeIntervalSince1970, 10))
        try values.encode(rounded(coordinate.latitude, 1_000_000))
        try values.encode(rounded(coordinate.longitude, 1_000_000))
        try values.encode(rounded(altitude, 10))
        try values.encode(rounded(speed, 100))
        try values.encode(rounded(accuracy, 1))
        if let heartRate { try values.encode(rounded(heartRate, 1)) }
    }
}

/// Combines the barometer with GPS height.
///
/// The barometer is precise but only knows changes. GPS knows the real height but jumps around.
/// The barometer drives the result, and GPS slowly corrects it, which also cancels drift from the weather.
public struct AltitudeFuser: Sendable {
    private var offset: Double?
    private var readings = 0.0

    public init() {}

    public mutating func altitude(gps: Double, verticalAccuracy: Double, barometer: Double?) -> Double {
        guard let barometer else { return gps }
        guard verticalAccuracy > 0 else { return barometer + (offset ?? gps - barometer) }
        let measured = gps - barometer
        guard let current = offset else {
            offset = measured
            readings = 1
            return gps
        }
        // Averages the first minutes, then follows with a time constant of about 10 minutes.
        readings = min(readings + 1, 600)
        let trust = min(1, 10 / max(verticalAccuracy, 1))
        let updated = current + (measured - current) * trust / readings
        offset = updated
        return barometer + updated
    }
}
