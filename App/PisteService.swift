import Foundation
import SkiCore

/// Loads pistes and lifts from OpenStreetMap. This is the only network request the app makes itself.
enum PisteService {
    /// Two public servers with the same data. Both are often full on busy days.
    private static let servers = [
        URL(string: "https://overpass-api.de/api/interpreter")!,
        URL(string: "https://overpass.private.coffee/api/interpreter")!
    ]
    /// Seconds to wait before each try. Later tries wait longer, as the servers ask.
    private static let waits: [Double] = [0, 2, 10, 20, 60, 120]

    /// Takes turns between the servers until one gives a complete answer.
    static func load(near place: Coordinate) async throws -> SkiArea {
        var failure: Error = URLError(.cannotLoadFromNetwork)
        for (turn, wait) in waits.enumerated() {
            try await Task.sleep(for: .seconds(wait))
            do {
                return try await load(near: place, from: servers[turn % servers.count])
            } catch {
                failure = error
            }
        }
        throw failure
    }

    private static func load(near place: Coordinate, from server: URL) async throws -> SkiArea {
        let bounds = Overpass.bounds(around: place)
        var request = URLRequest(url: server, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("SkiTracker/1.0", forHTTPHeaderField: "User-Agent")
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "data", value: Overpass.query(for: bounds))]
        // A plus sign would be read as a space.
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try Overpass.parse(data, bounds: bounds, near: place)
    }
}
