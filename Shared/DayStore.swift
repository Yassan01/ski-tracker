import Foundation
import SkiCore

/// Saves everything as files on the device. Nothing leaves it.
struct DayStore {
    private let folder: URL

    init(folder: URL = .applicationSupportDirectory.appending(path: "Ski")) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    // MARK: Days

    func days() -> [SkiDay] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasSuffix(".day.json") }
            .compactMap { read(SkiDay.self, $0) }
            .sorted { $0.start > $1.start }
    }

    /// The track goes first, so a day in the list always has one.
    func save(_ day: SkiDay, track: [TrackPoint]) throws {
        try write(track, trackFile(day.id))
        try write(day, folder.appending(path: "\(day.id).day.json"))
    }

    func track(for id: UUID) -> [TrackPoint] {
        read([TrackPoint].self, trackFile(id)) ?? []
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder.appending(path: "\(id).day.json"))
        try? FileManager.default.removeItem(at: trackFile(id))
    }

    func trackFile(_ id: UUID) -> URL { folder.appending(path: "\(id).track.json") }

    // MARK: Recording in progress

    private var recording: URL { folder.appending(path: "recording.json") }

    /// Called regularly while skiing, so a battery that dies in the cold costs seconds and not the day.
    func checkpoint(_ points: [TrackPoint]) { try? write(points, recording) }
    func unfinished() -> [TrackPoint]? { read([TrackPoint].self, recording) }
    func clearCheckpoint() { try? FileManager.default.removeItem(at: recording) }

    // MARK: Map and settings

    var areaFile: URL { folder.appending(path: "area.json") }
    func area() -> SkiArea? { read(SkiArea.self, areaFile) }
    func save(_ area: SkiArea) { try? write(area, areaFile) }

    func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? { read(type, folder.appending(path: "\(name).json")) }
    func store<T: Encodable>(_ value: T, _ name: String) { try? write(value, folder.appending(path: "\(name).json")) }

    private func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}

/// Tells the screenshot script that the first screen is up. Does nothing in normal use.
enum ScreenshotSignal {
    static func send() {
        guard ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        try? Data().write(to: .temporaryDirectory.appending(path: "ready"))
    }

    /// Reports what a screen found, so the script can check it and not only photograph it.
    static func note(_ text: String) {
        guard ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        try? Data(text.utf8).write(to: .temporaryDirectory.appending(path: "note"))
    }
}

/// A finished day on its way from the watch to the phone.
struct DayPackage: Codable {
    var day: SkiDay
    var track: [TrackPoint]
}
