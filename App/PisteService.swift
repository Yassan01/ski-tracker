import Foundation
import SkiCore

/// Loads pistes and lifts from OpenStreetMap. This is the only network request the app makes itself.
enum PisteService {
    private static let server = URL(string: "https://overpass-api.de/api/interpreter")!

    static func load(near place: Coordinate) async throws -> SkiArea {
        let bounds = Overpass.bounds(around: place)
        var request = URLRequest(url: server, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("SkiTracker (github.com/Yassan01/ski-tracker)", forHTTPHeaderField: "User-Agent")
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "data", value: Overpass.query(for: bounds))]
        // A plus sign would be read as a space.
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try Overpass.parse(data, bounds: bounds, near: place)
    }
}
