import Foundation

public struct Coordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(_ latitude: Double, _ longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    static let metersPerDegree = 111_320.0

    /// Position of `other` in meters east and north of this coordinate.
    /// Flat-earth math, which is exact enough inside one ski area.
    public func offset(to other: Coordinate) -> (x: Double, y: Double) {
        let scale = cos(latitude * .pi / 180)
        return (
            (other.longitude - longitude) * Self.metersPerDegree * scale,
            (other.latitude - latitude) * Self.metersPerDegree
        )
    }

    public func distance(to other: Coordinate) -> Double {
        let d = offset(to: other)
        return (d.x * d.x + d.y * d.y).squareRoot()
    }

    public func moved(east x: Double, north y: Double) -> Coordinate {
        let scale = cos(latitude * .pi / 180)
        return Coordinate(
            latitude + y / Self.metersPerDegree,
            longitude + x / (Self.metersPerDegree * scale)
        )
    }
}

public struct Bounds: Codable, Hashable, Sendable {
    public var south: Double
    public var west: Double
    public var north: Double
    public var east: Double

    public init(south: Double, west: Double, north: Double, east: Double) {
        self.south = south
        self.west = west
        self.north = north
        self.east = east
    }

    public init?(_ line: [Coordinate]) {
        guard let first = line.first else { return nil }
        self.init(south: first.latitude, west: first.longitude, north: first.latitude, east: first.longitude)
        for c in line {
            south = min(south, c.latitude)
            north = max(north, c.latitude)
            west = min(west, c.longitude)
            east = max(east, c.longitude)
        }
    }

    public var center: Coordinate { Coordinate((south + north) / 2, (west + east) / 2) }

    public func contains(_ c: Coordinate, margin meters: Double = 0) -> Bool {
        let lat = meters / Coordinate.metersPerDegree
        let lon = lat / max(0.1, cos(c.latitude * .pi / 180))
        return c.latitude >= south - lat && c.latitude <= north + lat
            && c.longitude >= west - lon && c.longitude <= east + lon
    }
}

public enum Polyline {
    public static func length(_ line: [Coordinate]) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// Closest spot on the line: how far away it is, and how far along the line.
    public static func nearest(to point: Coordinate, on line: [Coordinate]) -> (distance: Double, along: Double)? {
        guard let first = line.first else { return nil }
        guard line.count > 1 else { return (point.distance(to: first), 0) }
        var best = (distance: Double.infinity, along: 0.0)
        var travelled = 0.0
        var a = point.offset(to: first)
        for next in line.dropFirst() {
            let b = point.offset(to: next)
            let dx = b.x - a.x, dy = b.y - a.y
            let squared = dx * dx + dy * dy
            let t = squared == 0 ? 0 : min(1, max(0, -(a.x * dx + a.y * dy) / squared))
            let px = a.x + t * dx, py = a.y + t * dy
            let distance = (px * px + py * py).squareRoot()
            let length = squared.squareRoot()
            if distance < best.distance { best = (distance, travelled + t * length) }
            travelled += length
            a = b
        }
        return best
    }
}
