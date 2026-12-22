import MapKit
import SkiCore
import SwiftUI

extension Coordinate {
    var map: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

struct RunView: View {
    enum Graph: String, CaseIterable { case speed = "Speed", slope = "Slope" }

    @Environment(AppModel.self) private var model
    var day: SkiDay
    var run: Run
    @State private var graph = Graph.speed
    @State private var points: [TrackPoint] = []
    @State private var others: [TrackPoint] = []
    @State private var photos = DayPhotos()
    @State private var opened: PhotoSpot?
    private let units = Units.current

    /// The best other run on the same piste that day.
    private var rival: Run? {
        guard let piste = run.piste else { return nil }
        return day.runs.filter { $0.piste == piste && $0.number != run.number }.max { $0.topSpeed < $1.topSpeed }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    PisteBadge(tag: run.piste, size: 60)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(run.piste.title).font(.figure(42)).lineLimit(1).minimumScaleFactor(0.5)
                        Text("Run \(run.number), \(run.start.formatted(date: .omitted, time: .shortened)) to \(run.end.formatted(date: .omitted, time: .shortened))")
                            .foregroundStyle(Palette.muted)
                    }
                }
                track
                    .frame(height: 260)
                    .clipShape(.rect(cornerRadius: 28))
                HStack(alignment: .top) {
                    stat("\(units.speed(run.topSpeed))", "Top \(units.speedUnit)")
                    stat(units.height(run.drop).formatted(), "Drop \(units.heightUnit)")
                    stat("\(Int(run.steepest.rounded()))°", "Steepest")
                    if let rate = run.heartRate {
                        stat("\(Int(rate.rounded()))", "Heart rate")
                    } else {
                        stat("\(units.speed(run.movingSpeed))", "Average")
                    }
                }
                Picker("Graph", selection: $graph) {
                    ForEach(Graph.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                chart
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Palette.snow)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let store = model.store, id = day.id
            let all = await Task.detached { store.track(for: id) }.value
            func part(_ r: Run) -> [TrackPoint] { r.last < all.count ? Array(all[r.first...r.last]) : [] }
            points = part(run)
            others = rival.map(part) ?? []
            await photos.load(day, track: all)
        }
        .fullScreenCover(item: $opened) { PhotoViewer(photos: ownPhotos, day: day, selected: $0.id) }
    }

    private func stat(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.figure(38))
            Text(name).font(.footnote).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Map

    private var ownPhotos: [PhotoSpot] { photos.spots.filter { $0.run == run.number } }

    private var track: some View {
        Map(interactionModes: [.pan, .zoom]) {
            ForEach(bands) { band in
                MapPolyline(coordinates: band.line.map(\.map))
                    .stroke(band.color, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            if let first = points.first, let last = points.last {
                Annotation("Start", coordinate: first.coordinate.map) { dot(.white) }.annotationTitles(.hidden)
                Annotation("End", coordinate: last.coordinate.map) { dot(Palette.ink) }.annotationTitles(.hidden)
            }
            ForEach(PhotoSpot.groups(ownPhotos, within: 60)) { group in
                Annotation("Photo", coordinate: group.place.map) {
                    Button { opened = group.photos[0] } label: { PhotoPin(group: group) }.buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
    }

    private func dot(_ fill: Color) -> some View {
        Circle().fill(fill).stroke(Palette.ink, lineWidth: 4).frame(width: 14, height: 14)
    }

    private struct Band: Identifiable {
        var id: Int
        var line: [Coordinate]
        var color: Color
    }

    /// The track cut into pieces, stronger where you were faster.
    private var bands: [Band] {
        let shades = [0.3, 0.5, 0.75, 1].map { run.piste.color.opacity($0) }
        let top = max(run.topSpeed, 1)
        var out: [Band] = []
        var level = -1
        for p in points {
            let share = p.speed / top
            let next = share < 0.6 ? 0 : share < 0.75 ? 1 : share < 0.9 ? 2 : 3
            if next != level {
                let joint = out.last?.line.last
                out.append(Band(id: out.count, line: joint.map { [$0] } ?? [], color: shades[next]))
                level = next
            }
            out[out.count - 1].line.append(p.coordinate)
        }
        return out.filter { $0.line.count > 1 }
    }

    // MARK: Graph

    private var chart: some View {
        let mine = values(points), theirs = graph == .speed ? values(others) : []
        let top = max(mine.max() ?? 1, theirs.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottom) {
                Rectangle().fill(Palette.line).frame(height: 1.5)
                Trace(values: theirs, top: top).stroke(Color(hex: 0x7A8794), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                Trace(values: mine, top: top).stroke(run.piste.color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 140)
            .accessibilityLabel(graph == .speed ? "Speed from top to bottom" : "Slope from top to bottom")
            HStack(spacing: 8) {
                Capsule().fill(run.piste.color).frame(width: 18, height: 5)
                if graph == .speed {
                    Text("Run \(run.number), top \(units.speedText(run.topSpeed))").bold()
                    Spacer()
                    if let rival, !others.isEmpty {
                        Capsule().fill(Color(hex: 0x7A8794)).frame(width: 18, height: 3)
                        Text("Run \(rival.number), top \(units.speed(rival.topSpeed))")
                    }
                } else {
                    Text("Slope from top to bottom, up to \(Int(run.steepest.rounded()))°").bold()
                }
            }
            .font(.subheadline)
        }
    }

    /// Sixty evenly spaced values along the way down.
    private func values(_ points: [TrackPoint]) -> [Double] {
        guard points.count > 2 else { return [] }
        var travelled = [0.0]
        for (a, b) in zip(points, points.dropFirst()) { travelled.append(travelled.last! + a.coordinate.distance(to: b.coordinate)) }
        guard let total = travelled.last, total > 0 else { return [] }
        var i = 0
        return (0..<60).map { step in
            let goal = total * Double(step) / 59
            while i < points.count - 1, travelled[i] < goal { i += 1 }
            return graph == .speed ? points[i].speed : max(0, Track.slope(points[max(0, i - 40)...i], over: 60))
        }
    }
}

struct Trace: Shape {
    var values: [Double]
    var top: Double

    func path(in rect: CGRect) -> Path {
        guard values.count > 1 else { return Path() }
        return Path { p in
            p.addLines(values.enumerated().map { i, v in
                CGPoint(
                    x: rect.minX + rect.width * CGFloat(i) / CGFloat(values.count - 1),
                    y: rect.maxY - rect.height * 0.95 * v / top
                )
            })
        }
    }
}
