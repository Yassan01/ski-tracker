import Foundation

/// What friends see of each other. It is locked on the phone before it is sent.
public struct FriendPosition: Codable, Hashable, Sendable {
    public var name: String
    public var place: Coordinate
    public var altitude: Double
    public var time: Date
    public var phase: RunDetector.Phase
    public var piste: PisteTag?
    public var lift: String?

    public init(name: String, place: Coordinate, altitude: Double, time: Date, phase: RunDetector.Phase, piste: PisteTag? = nil, lift: String? = nil) {
        self.name = name
        self.place = place
        self.altitude = altitude
        self.time = time
        self.phase = phase
        self.piste = piste
        self.lift = lift
    }

    /// Nil until the first position of the day is known.
    public init?(name: String, live: LiveState) {
        guard let place = live.place, let altitude = live.altitude else { return nil }
        func rounded(_ degrees: Double) -> Double { (degrees * 100_000).rounded() / 100_000 }
        self.init(
            name: name,
            place: Coordinate(rounded(place.latitude), rounded(place.longitude)),
            altitude: altitude.rounded(),
            time: live.updated,
            phase: live.phase,
            piste: live.phase == .run ? live.piste : nil,
            lift: live.phase == .lift ? live.lift : nil
        )
    }

    public enum Age: Sendable { case fresh, old, gone }

    /// Old means the friend has probably moved on. Gone matches the time after which the server forgets.
    public func age(at now: Date) -> Age {
        let seconds = now.timeIntervalSince(time)
        return seconds < 300 ? .fresh : seconds < 7200 ? .old : .gone
    }
}

/// The link that lets a friend into the group. The key sits after the #, which browsers don't send to the server.
public struct Invite: Hashable, Sendable {
    public var server: URL
    /// 32 random bytes that lock and unlock every position in the group.
    public var key: Data

    public init?(server: URL, key: Data) {
        guard key.count == 32, let server = Self.server(from: server.absoluteString) else { return nil }
        self.server = server
        self.key = key
    }

    /// Reads `https://server/join#key` and `skitracker://join?server=...&key=...`.
    public init?(_ text: String) {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        if parts.scheme == "skitracker" {
            func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
            guard parts.host == "join", let address = value("server"), let server = Self.server(from: address),
                  let key = value("key").flatMap(Data.init(base64url:)) else { return nil }
            self.init(server: server, key: key)
        } else {
            guard parts.path == "/join", let key = parts.fragment.flatMap(Data.init(base64url:)),
                  let server = Self.server(from: text) else { return nil }
            self.init(server: server, key: key)
        }
    }

    public var link: URL { URL(string: "\(server.absoluteString)/join#\(key.base64url)")! }

    /// Cleans up a typed address. Only secure addresses count, except for a server on the same computer.
    public static func server(from text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let parts = URLComponents(string: text), let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil else { return nil }
        let scheme = parts.scheme?.lowercased()
        guard scheme == "https" ? host.contains(".") : scheme == "http" && host == "localhost" else { return nil }
        var clean = URLComponents()
        clean.scheme = scheme
        clean.host = host
        clean.port = parts.port
        return clean.url
    }
}

extension Data {
    public init?(base64url text: String) {
        guard text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        var plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while plain.count % 4 != 0 { plain += "=" }
        self.init(base64Encoded: plain)
    }

    public var base64url: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
