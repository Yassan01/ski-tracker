import SkiCore
import SwiftUI

/// One run's way down, ready for drawing.
struct RunLine: Identifiable, Hashable {
    var id: Int
    var color: Color
    var line: [Coordinate]
}

extension SkiDay {
    /// Every run from the track, thinned out so a whole day draws quickly.
    func lines(on track: [TrackPoint]) -> [RunLine] {
        runs.compactMap { run in
            guard run.first < run.last, run.last < track.count else { return nil }
            let step = max(1, (run.last - run.first) / 150)
            var line = stride(from: run.first, to: run.last, by: step).map { track[$0].coordinate }
            line.append(track[run.last].coordinate)
            return RunLine(id: run.number, color: run.piste.color, line: line)
        }
    }
}

/// The runs as lines seen from above, without a map behind them.
struct RunLines: View {
    var runs: [RunLine]

    var body: some View {
        Canvas { context, size in
            guard let bounds = Bounds(runs.flatMap(\.line)) else { return }
            let middle = bounds.center
            let corner = middle.offset(to: Coordinate(bounds.north, bounds.east))
            let width = Double(size.width) / 2, height = Double(size.height) / 2
            let scale = Swift.min((width - 8) / Swift.max(corner.x, 1), (height - 8) / Swift.max(corner.y, 1))
            func path(_ run: RunLine) -> Path {
                let points = run.line.map { place -> CGPoint in
                    let d = middle.offset(to: place)
                    return CGPoint(x: width + d.x * scale, y: height - d.y * scale)
                }
                return Path { $0.addLines(points) }
            }
            for run in runs {
                // A light edge keeps crossing runs apart.
                context.stroke(path(run), with: .color(Palette.snow), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                context.stroke(path(run), with: .color(run.color), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityLabel("Your runs from above")
    }
}

/// A picture of the day to send to friends, made for 1080 by 1350 pixels.
struct DayCard: View {
    enum Style: String, CaseIterable, Identifiable {
        case runs = "Runs", height = "Height", photo = "Photo"
        var id: Self { self }
    }

    static let width: CGFloat = 360, height: CGFloat = 450

    var day: SkiDay
    var style: Style
    var lines: [RunLine]
    var photo: UIImage?
    private let units = Units.current
    private var onPhoto: Bool { style == .photo && photo != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.resort ?? "Ski day").font(.figure(40)).lineLimit(1).minimumScaleFactor(0.5)
                Spacer(minLength: 12)
                Text(day.start, format: .dateTime.day().month(.abbreviated).year())
                    .font(.system(size: 15, weight: .semibold))
            }
            Group {
                switch style {
                case .runs: RunLines(runs: lines)
                case .height: DayProfile(day: day).padding(.vertical, 40)
                case .photo: Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 14)
            Text("\(units.heightText(day.drop)) down")
                .font(.figure(66))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.vertical, -6)
            HStack {
                Text(day.runs.count == 1 ? "1 run" : "\(day.runs.count) runs")
                Spacer()
                Text(units.lengthText(day.length))
                Spacer()
                Text("Top \(units.speedText(day.topSpeed))")
            }
            .font(.figure(27))
        }
        .padding(26)
        .foregroundStyle(onPhoto ? Color.white : Palette.ink)
        .frame(width: Self.width, height: Self.height)
        .background { background }
        .clipped()
    }

    @ViewBuilder private var background: some View {
        if onPhoto, let photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: Self.width, height: Self.height)
                .overlay {
                    LinearGradient(stops: [
                        .init(color: Palette.ink.opacity(0.55), location: 0),
                        .init(color: Palette.ink.opacity(0), location: 0.3),
                        .init(color: Palette.ink.opacity(0), location: 0.5),
                        .init(color: Palette.ink.opacity(0.85), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
        } else {
            Palette.snow
        }
    }
}

/// Lets you pick a look for the card, then hands the picture to the share menu.
struct ShareDaySheet: View {
    @Environment(\.dismiss) private var dismiss
    var day: SkiDay
    var lines: [RunLine]
    var photos: [PhotoSpot]
    @State private var style = DayCard.Style.runs
    @State private var picked: String?
    @State private var photo: UIImage?
    @State private var file: URL?
    @State private var image: UIImage?

    private struct Look: Equatable {
        var style: DayCard.Style
        var photo: ObjectIdentifier?
    }

    private var card: DayCard { DayCard(day: day, style: style, lines: lines, photo: photo) }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("Share your day").font(.figure(34))
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(.white, in: .circle)
                    .buttonStyle(.plain)
            }
            card
                .clipShape(.rect(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Palette.soft, lineWidth: 1))
                .accessibilityElement(children: .combine)
            Picker("Look", selection: $style) {
                ForEach(DayCard.Style.allCases.filter { $0 != .photo || !photos.isEmpty }) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if style == .photo, photos.count > 1 { strip }
            Spacer(minLength: 0)
            if let file, let image {
                ShareLink(item: file, preview: SharePreview("Ski day", image: Image(uiImage: image))) {
                    Text("Share picture")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(Palette.ink, in: .rect(cornerRadius: 22))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.snow)
        .task(id: picked) {
            guard let id = picked ?? photos.first?.id else { return }
            photo = await DayPhotos.image(id, side: 1600)
        }
        .task(id: Look(style: style, photo: photo.map { ObjectIdentifier($0) })) { render() }
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(photos) { spot in
                    let on = spot.id == (picked ?? photos.first?.id)
                    Button { picked = spot.id } label: {
                        PhotoThumb(id: spot.id, side: 56)
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Palette.ink : .clear, lineWidth: 3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo from \(spot.time.formatted(date: .omitted, time: .shortened))")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .frame(height: 56)
    }

    private func render() {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.isOpaque = true
        guard let made = renderer.uiImage, let data = made.jpegData(compressionQuality: 0.92) else { return }
        let url = URL.temporaryDirectory.appending(path: "Ski day \(day.start.formatted(.iso8601.year().month().day())).jpg")
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        image = made
        file = url
        ScreenshotSignal.note("card \(Int(made.size.width * made.scale))x\(Int(made.size.height * made.scale))")
    }
}
