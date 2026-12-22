import CoreLocation
import Photos
import SkiCore
import SwiftUI

/// Finds the photos you took on a ski day. They are only read, never copied or sent.
@MainActor @Observable
final class DayPhotos {
    private(set) var spots: [PhotoSpot] = []
    private(set) var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    var isAllowed: Bool { access == .authorized || access == .limited }

    func load(_ day: SkiDay, track: [TrackPoint]) async {
        access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard isAllowed else { return }
        let start = day.start, end = day.end, runs = day.runs
        spots = await Task.detached {
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@", start as NSDate, end as NSDate)
            var stamps: [PhotoStamp] = []
            PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
                guard !asset.mediaSubtypes.contains(.photoScreenshot), let time = asset.creationDate else { return }
                let place = asset.location.map { Coordinate($0.coordinate.latitude, $0.coordinate.longitude) }
                stamps.append(PhotoStamp(id: asset.localIdentifier, time: time, place: place))
            }
            return PhotoSpot.find(stamps, on: track, runs: runs)
        }.value
    }

    func ask(_ day: SkiDay, track: [TrackPoint]) async {
        access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        await load(day, track: track)
    }

    /// `side` is the wanted size in pixels.
    static func image(_ id: String, side: CGFloat, fills: Bool = true) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        // Calls back exactly once, which the continuation needs.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { done in
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: side, height: side), contentMode: fills ? .aspectFill : .aspectFit, options: options
            ) { image, _ in done.resume(returning: image) }
        }
    }

    #if targetEnvironment(simulator)
    /// Puts drawn photos in the simulator's library, so the screenshots go through the real photo search.
    static func addSamples(to day: SkiDay, track: [TrackPoint]) async {
        let earlier = DayPhotos()
        await earlier.load(day, track: track)
        guard earlier.spots.isEmpty else { return }
        let midnight = Calendar.current.startOfDay(for: day.start)
        let moments = [592.0, 592.2, 650, 702].compactMap { minute in
            track.first { $0.time >= midnight.addingTimeInterval(minute * 60) }
        }
        try? await PHPhotoLibrary.shared().performChanges {
            for (i, point) in moments.enumerated() {
                let request = PHAssetChangeRequest.creationRequestForAsset(from: sample(i))
                request.creationDate = point.time
                request.location = CLLocation(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
            }
        }
    }

    private nonisolated static func sample(_ i: Int) -> UIImage {
        let size = CGSize(width: 900, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let skies: [UIColor] = [.systemBlue, .systemTeal, .systemIndigo, .systemCyan]
            skies[i % 4].setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (level, white) in [(0.45, 0.72), (0.6, 0.86), (0.75, 1.0)] {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: size.height))
                for step in 0...12 {
                    let x = Double(step) / 12
                    let y = level + 0.09 * sin(x * 9 + Double(i) * 2 + level * 20) + 0.04 * sin(x * 23 + level * 50)
                    path.addLine(to: CGPoint(x: x * size.width, y: y * size.height))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.close()
                UIColor(white: white, alpha: 1).setFill()
                path.fill()
            }
        }
    }
    #endif
}

struct PhotoThumb: View {
    var id: String
    var side: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Palette.soft
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .frame(width: side, height: side)
        .clipped()
        .task(id: id) { image = await DayPhotos.image(id, side: side * 3) }
    }
}

/// One or more photos taken at the same spot.
struct PhotoPin: View {
    var group: PhotoSpot.Group

    var body: some View {
        PhotoThumb(id: group.photos[0].id, side: 46)
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 3))
            .overlay(alignment: .topTrailing) {
                if group.photos.count > 1 {
                    Text("\(group.photos.count)")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(Palette.ink, in: .capsule)
                        .offset(x: 8, y: -8)
                }
            }
            .shadow(color: Palette.ink.opacity(0.25), radius: 4, y: 2)
            .accessibilityElement()
            .accessibilityLabel(group.photos.count == 1 ? "Photo" : "\(group.photos.count) photos")
    }
}

/// Full screen photos. Swipe goes through the day in order.
struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    var photos: [PhotoSpot]
    var day: SkiDay
    @State var selected: String

    var body: some View {
        TabView(selection: $selected) {
            ForEach(photos) { FullPhoto(id: $0.id).tag($0.id) }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Palette.ink)
        .overlay(alignment: .topTrailing) {
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.headline)
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .background(.white, in: .circle)
                .padding(16)
        }
        .safeAreaInset(edge: .bottom) {
            if let photo = photos.first(where: { $0.id == selected }) { caption(photo) }
        }
        .preferredColorScheme(.dark)
    }

    private func caption(_ photo: PhotoSpot) -> some View {
        let run = day.runs.first { $0.number == photo.run }
        return HStack(spacing: 12) {
            if let run { PisteBadge(tag: run.piste, size: 44, inverted: true) }
            VStack(alignment: .leading, spacing: 0) {
                Text(run?.piste.title ?? "Between runs").font(.figure(30)).lineLimit(1)
                Text([run.map { "Run \($0.number)" }, photo.time.formatted(date: .omitted, time: .shortened)].compactMap { $0 }.joined(separator: ", "))
            }
            Spacer()
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(Palette.ink)
    }
}

private struct FullPhoto: View {
    var id: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Palette.ink
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else if failed {
                Text("This photo can't be loaded right now.").foregroundStyle(.white)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task {
            image = await DayPhotos.image(id, side: 2400, fills: false)
            failed = image == nil
        }
    }
}
