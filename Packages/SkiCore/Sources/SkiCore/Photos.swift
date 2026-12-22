import Foundation

/// What the photo library knows about a photo.
public struct PhotoStamp: Hashable, Sendable {
    public var id: String
    public var time: Date
    public var place: Coordinate?

    public init(id: String, time: Date, place: Coordinate?) {
        self.id = id
        self.time = time
        self.place = place
    }
}

/// A photo and the spot on the mountain where it was taken.
public struct PhotoSpot: Hashable, Identifiable, Sendable {
    public var id: String
    public var time: Date
    public var place: Coordinate
    /// The number of the run it was taken on, or nil on a lift or during a break.
    public var run: Int?

    /// Puts photos on the day's track, oldest first.
    ///
    /// The time decides the spot, because the track is more exact than the place a camera saves. The camera's place is
    /// only used as proof that the photo was taken here. Without it, a picture a friend sent you would count as yours.
    public static func find(_ photos: [PhotoStamp], on track: [TrackPoint], runs: [Run]) -> [PhotoSpot] {
        photos.compactMap { photo in
            guard let taken = photo.place, let index = nearest(to: photo.time, in: track) else { return nil }
            let point = track[index]
            guard abs(point.time.timeIntervalSince(photo.time)) <= 120, point.coordinate.distance(to: taken) <= 500 else { return nil }
            let run = runs.first { $0.first <= index && index <= $0.last }
            return PhotoSpot(id: photo.id, time: photo.time, place: point.coordinate, run: run?.number)
        }
        .sorted { $0.time < $1.time }
    }

    private static func nearest(to time: Date, in track: [TrackPoint]) -> Int? {
        guard !track.isEmpty else { return nil }
        var low = 0, high = track.count - 1
        while low < high {
            let middle = (low + high) / 2
            if track[middle].time < time { low = middle + 1 } else { high = middle }
        }
        if low > 0, time.timeIntervalSince(track[low - 1].time) < track[low].time.timeIntervalSince(time) { return low - 1 }
        return low
    }

    /// Photos too close together to show side by side.
    public struct Group: Hashable, Identifiable, Sendable {
        public var photos: [PhotoSpot]
        public var id: String { photos[0].id }
        public var place: Coordinate { photos[0].place }
    }

    public static func groups(_ photos: [PhotoSpot], within reach: Double) -> [Group] {
        var groups: [Group] = []
        for photo in photos {
            if let i = groups.firstIndex(where: { $0.place.distance(to: photo.place) < reach }) {
                groups[i].photos.append(photo)
            } else {
                groups.append(Group(photos: [photo]))
            }
        }
        return groups
    }
}
