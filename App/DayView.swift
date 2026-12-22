import SkiCore
import SwiftUI

/// Height through the day, with each run in its piste color.
struct DayProfile: View {
    var day: SkiDay
    var colored = true
    var selected: Int?

    var body: some View {
        Canvas { context, size in
            guard let low = day.profile.map(\.altitude).min(), let high = day.profile.map(\.altitude).max(),
                  high > low, day.end > day.start else { return }
            let edge: CGFloat = 6
            func place(_ p: HeightPoint) -> CGPoint {
                CGPoint(
                    x: edge + (size.width - 2 * edge) * p.time.timeIntervalSince(day.start) / day.end.timeIntervalSince(day.start),
                    y: edge + (size.height - 2 * edge) * (high - p.altitude) / (high - low)
                )
            }
            func line(_ points: [HeightPoint]) -> Path {
                Path { $0.addLines(points.map(place)) }
            }
            func style(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }

            context.stroke(line(day.profile), with: .color(colored ? Palette.line : Palette.ink), style: style(colored ? 2 : 2.5))
            guard colored else { return }
            for run in day.runs {
                let part = day.profile.filter { $0.time >= run.start && $0.time <= run.end }
                context.stroke(line(part), with: .color(run.piste.color), style: style(run.number == selected ? 9 : 4))
            }
        }
        .accessibilityLabel("Height through the day")
    }
}

struct DayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var day: SkiDay
    @State private var selected: Int?
    @State private var opened: Run?
    @State private var gpx: URL?
    @State private var track: [TrackPoint] = []
    @State private var lines: [RunLine] = []
    @State private var photos = DayPhotos()
    @State private var shares = false
    @State private var showsMap = false
    @State private var asksToDelete = false
    private let units = Units.current

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text([day.resort, day.start.formatted(.dateTime.weekday(.wide).day().month(.wide))].compactMap { $0 }.joined(separator: ", "))
                        .foregroundStyle(Palette.muted)
                    Text("\(units.heightText(day.drop)) down")
                        .font(.figure(72))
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
                    .font(.figure(32))
                }
                VStack(spacing: 4) {
                    DayProfile(day: day, selected: selected).frame(height: 150)
                    HStack {
                        Text(day.start, format: .dateTime.hour().minute())
                        Spacer()
                        Text("Highest \(units.heightText(day.profile.map(\.altitude).max() ?? 0))")
                        Spacer()
                        Text(day.end, format: .dateTime.hour().minute())
                    }
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                }
                if !lines.isEmpty { map }
                VStack(spacing: 0) {
                    ForEach(day.runs) { run in
                        NavigationLink(value: RunLink(day: day, run: run)) { row(run) }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { selected = run.number })
                    }
                }
                .padding(.vertical, 8)
                .background(.white, in: .rect(cornerRadius: 28))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Palette.snow)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: RunLink.self) { RunView(day: $0.day, run: $0.run) }
        .navigationDestination(item: $opened) { RunView(day: day, run: $0) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Share your day", systemImage: "square.and.arrow.up") { shares = true }.disabled(lines.isEmpty)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if let gpx { ShareLink("Export GPX", item: gpx) }
                    Button("Delete day", systemImage: "trash", role: .destructive) { asksToDelete = true }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Delete this day?", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("Delete day", role: .destructive) {
                model.delete(day)
                dismiss()
            }
        } message: {
            Text("The recording is removed from this iPhone and can't be brought back.")
        }
        .sheet(isPresented: $shares) {
            ShareDaySheet(day: day, lines: lines, photos: photos.spots, style: model.demoScreen == "photocard" ? .photo : .runs)
        }
        .fullScreenCover(isPresented: $showsMap) { DayMapScreen(day: day, lines: lines, photos: photos.spots) }
        .task {
            if let number = model.opensRun { opened = day.runs.first { $0.number == number } }
            let store = model.store, id = day.id
            track = await Task.detached { store.track(for: id) }.value
            lines = day.lines(on: track)
            await photos.load(day, track: track)
            switch model.demoScreen {
            case "photos": ScreenshotSignal.note("\(photos.spots.count) photos")
            case "viewer":
                ScreenshotSignal.note("\(photos.spots.count) photos")
                showsMap = true
            case "share", "photocard": shares = true
            default: break
            }
            gpx = await exportFile()
        }
    }

    private var map: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { showsMap = true } label: {
                DayMap(lines: lines, photos: photos.spots, moves: false)
                    .frame(height: 230)
                    .allowsHitTesting(false)
                    .clipShape(.rect(cornerRadius: 28))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement()
            .accessibilityLabel(photos.spots.isEmpty ? "Map of your runs" : "Map of your runs with \(photos.spots.count) photos")
            .accessibilityAddTraits(.isButton)
            switch photos.access {
            case .notDetermined:
                photoButton("Show photos from this day") { Task { await photos.ask(day, track: track) } }
            case .denied:
                photoButton("Photos are turned off in Settings") {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(settings) }
                }
            default:
                EmptyView()
            }
        }
    }

    private func photoButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "photo.on.rectangle")
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(.white, in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    private func row(_ run: Run) -> some View {
        HStack(spacing: 12) {
            PisteBadge(tag: run.piste)
            VStack(alignment: .leading, spacing: 0) {
                Text(run.piste.title).font(.headline).lineLimit(1)
                Text([run.piste?.difficulty?.label, units.lengthText(run.length)].compactMap { $0 }.joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 4)
            Text(units.heightText(run.drop)).font(.figure(24))
            Text(units.speedText(run.topSpeed)).font(.figure(24)).frame(width: 76, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func exportFile() async -> URL? {
        let points = track, day = day
        return await Task.detached {
            let name = "Ski day \(day.start.formatted(.iso8601.year().month().day()))"
            let url = URL.temporaryDirectory.appending(path: "\(name).gpx")
            let text = GPX.file(name: day.resort ?? name, points: points)
            return (try? text.write(to: url, atomically: true, encoding: .utf8)) == nil ? nil : url
        }.value
    }
}

struct RunLink: Hashable {
    var day: SkiDay
    var run: Run
}
