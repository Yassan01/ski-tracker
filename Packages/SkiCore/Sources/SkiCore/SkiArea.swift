import Foundation

/// How hard a piste is, using the names OpenStreetMap uses.
public enum PisteDifficulty: String, Codable, CaseIterable, Sendable {
    case novice, easy, intermediate, advanced, expert, freeride
}

/// Identifies a piste the way signs on the mountain do.
public struct PisteTag: Codable, Hashable, Sendable {
    public var ref: String?
    public var name: String?
    public var difficulty: PisteDifficulty?

    public init(ref: String?, name: String?, difficulty: PisteDifficulty?) {
        self.ref = ref
        self.name = name
        self.difficulty = difficulty
    }

    public var title: String {
        if let name { return name }
        if let ref { return "Piste \(ref)" }
        return "Unnamed piste"
    }
}

public struct Piste: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var tag: PisteTag
    public var line: [Coordinate]
    public var bounds: Bounds

    public init?(id: Int, tag: PisteTag, line: [Coordinate]) {
        guard line.count > 1, let bounds = Bounds(line) else { return nil }
        self.id = id
        self.tag = tag
        self.line = line
        self.bounds = bounds
    }
}

public struct Lift: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var name: String?
    public var line: [Coordinate]
    public var bounds: Bounds

    public init?(id: Int, name: String?, line: [Coordinate]) {
        guard line.count > 1, let bounds = Bounds(line) else { return nil }
        self.id = id
        self.name = name
        self.line = line
        self.bounds = bounds
    }
}

/// Pistes and lifts around one place, saved on the device so it works without signal.
public struct SkiArea: Codable, Hashable, Sendable {
    public var name: String?
    public var bounds: Bounds
    public var pistes: [Piste]
    public var lifts: [Lift]
    public var fetched: Date

    public init(name: String?, bounds: Bounds, pistes: [Piste], lifts: [Lift], fetched: Date) {
        self.name = name
        self.bounds = bounds
        self.pistes = pistes
        self.lifts = lifts
        self.fetched = fetched
    }

    public func piste(at point: Coordinate, within reach: Double = 40) -> Piste? {
        nearest(pistes, to: point, within: reach, line: \.line, bounds: \.bounds)
    }

    public func lift(at point: Coordinate, within reach: Double = 40) -> Lift? {
        nearest(lifts, to: point, within: reach, line: \.line, bounds: \.bounds)
    }

    private func nearest<T>(_ items: [T], to point: Coordinate, within reach: Double, line: KeyPath<T, [Coordinate]>, bounds: KeyPath<T, Bounds>) -> T? {
        var best: (item: T, distance: Double)?
        for item in items where item[keyPath: bounds].contains(point, margin: reach) {
            guard let hit = Polyline.nearest(to: point, on: item[keyPath: line]), hit.distance <= reach else { continue }
            if hit.distance < best?.distance ?? .infinity { best = (item, hit.distance) }
        }
        return best?.item
    }
}

/// Builds the request for piste data and reads the answer. Data © OpenStreetMap contributors, ODbL.
public enum Overpass {
    static let lifts = "cable_car|gondola|mixed_lift|chair_lift|drag_lift|t-bar|j-bar|platter|rope_tow|magic_carpet"

    /// Rounded outward to a coarse grid, so the server sees the ski area and not where you stand.
    public static func bounds(around c: Coordinate) -> Bounds {
        let grid = 0.05
        func down(_ v: Double) -> Double { ((v / grid).rounded(.down) - 1) * grid }
        func up(_ v: Double) -> Double { ((v / grid).rounded(.up) + 1) * grid }
        return Bounds(south: down(c.latitude), west: down(c.longitude), north: up(c.latitude), east: up(c.longitude))
    }

    public static func query(for b: Bounds) -> String {
        let box = [b.south, b.west, b.north, b.east].map { String(format: "%.4f", $0) }.joined(separator: ",")
        return """
        [out:json][timeout:60];
        (
        way["piste:type"="downhill"]["area"!="yes"](\(box));
        way["aerialway"~"^(\(lifts))$"](\(box));
        way["landuse"="winter_sports"]["name"](\(box));
        relation["landuse"="winter_sports"]["name"](\(box));
        );
        out tags geom;
        """
    }

    private struct Answer: Decodable {
        struct Position: Decodable { var lat: Double; var lon: Double }
        struct Box: Decodable { var minlat: Double; var minlon: Double; var maxlat: Double; var maxlon: Double }
        struct Element: Decodable {
            var type: String
            var id: Int
            var tags: [String: String]?
            var geometry: [Position?]?
            var bounds: Box?
        }
        var elements: [Element]
        /// Set when the server gave up halfway, although it reports success.
        var remark: String?
    }

    public struct Incomplete: Error {
        public var reason: String
    }

    public static func parse(_ data: Data, bounds: Bounds, near: Coordinate, now: Date = Date()) throws -> SkiArea {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        if let remark = answer.remark, remark.contains("error") { throw Incomplete(reason: remark) }
        var pistes: [Piste] = []
        var lifts: [Lift] = []
        var names: [(name: String, distance: Double)] = []
        for e in answer.elements {
            let tags = e.tags ?? [:]
            let line = (e.geometry ?? []).compactMap { $0 }.map { Coordinate($0.lat, $0.lon) }
            if tags["piste:type"] == "downhill" {
                let tag = PisteTag(
                    ref: tags["piste:ref"] ?? tags["ref"],
                    name: tags["piste:name"] ?? tags["name"],
                    difficulty: tags["piste:difficulty"].flatMap(PisteDifficulty.init(rawValue:))
                )
                if let piste = Piste(id: e.id, tag: tag, line: line) { pistes.append(piste) }
            } else if tags["aerialway"] != nil {
                if let lift = Lift(id: e.id, name: tags["name"] ?? tags["ref"], line: line) { lifts.append(lift) }
            } else if let name = tags["name"], let b = e.bounds {
                let box = Bounds(south: b.minlat, west: b.minlon, north: b.maxlat, east: b.maxlon)
                names.append((name, box.contains(near) ? 0 : box.center.distance(to: near)))
            }
        }
        let name = names.min { $0.distance < $1.distance }?.name
        return SkiArea(name: name, bounds: bounds, pistes: pistes, lifts: lifts, fetched: now)
    }
}
