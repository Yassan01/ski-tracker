import MapKit
import SkiCore
import SwiftUI

struct PisteMapView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera = MapCameraPosition.automatic
    @State private var selected: PisteTag?
    @State private var hidden: Set<String> = []

    /// One sign per piste, on its longest piece.
    private var signs: [Piste] {
        var longest: [PisteTag: Piste] = [:]
        for piste in model.area?.pistes ?? [] where piste.tag.ref != nil || piste.tag.name != nil {
            if let other = longest[piste.tag], other.line.count >= piste.line.count { continue }
            longest[piste.tag] = piste
        }
        return longest.values.sorted { $0.id < $1.id }
    }

    private var labels: [String] {
        let used = Set((model.area?.pistes ?? []).compactMap { $0.tag.difficulty?.label })
        return ["Green", "Blue", "Red", "Black"].filter(used.contains)
    }

    var body: some View {
        Map(position: $camera) {
            ForEach(model.area?.lifts ?? []) { lift in
                MapPolyline(coordinates: lift.line.map(\.map)).stroke(Palette.ink, lineWidth: 2.5)
            }
            ForEach(model.area?.pistes ?? []) { piste in
                MapPolyline(coordinates: piste.line.map(\.map))
                    .stroke(
                        Optional(piste.tag).color.opacity(isHidden(piste.tag) ? 0.18 : 1),
                        style: StrokeStyle(lineWidth: piste.tag == selected ? 9 : 4, lineCap: .round, lineJoin: .round)
                    )
            }
            ForEach(signs) { piste in
                if !isHidden(piste.tag) {
                    Annotation(piste.tag.title, coordinate: piste.line[piste.line.count / 2].map) {
                        Button {
                            selected = piste.tag
                            model.friends.selected = nil
                        } label: {
                            PisteBadge(tag: piste.tag, size: 34)
                                .overlay(Circle().stroke(.white, lineWidth: 3))
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(piste.tag.title), \(piste.tag.difficulty?.label ?? "unknown difficulty")")
                    }
                    .annotationTitles(.hidden)
                }
            }
            ForEach(model.friends.people) { friend in
                Annotation(friend.position.name, coordinate: friend.position.place.map, anchor: .bottom) {
                    Button { model.friends.selected = friend.id } label: {
                        FriendPin(friend: friend, now: model.friends.checked, selected: friend.id == model.friends.selected)
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
            if !model.isDemo { UserAnnotation() }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .safeAreaInset(edge: .top) { filters }
        .safeAreaInset(edge: .bottom) { sheet }
        .onAppear {
            if selected == nil { selected = model.live?.lastRun?.piste ?? signs.first?.tag }
        }
        .onChange(of: model.friends.selected) { if !model.isDemo { goToFriend() } }
        .task(id: scenePhase) {
            // Only while the map is on screen, to save battery.
            while !Task.isCancelled, scenePhase == .active, !model.isDemo {
                await model.friends.refresh()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    private var friend: Friend? { model.friends.people.first { $0.id == model.friends.selected } }

    private func goToFriend() {
        guard let friend else { return }
        withAnimation {
            camera = .region(MKCoordinateRegion(center: friend.position.place.map, latitudinalMeters: 1800, longitudinalMeters: 1800))
        }
    }

    private func isHidden(_ tag: PisteTag) -> Bool {
        tag.difficulty.map { hidden.contains($0.label) } ?? false
    }

    private var filters: some View {
        HStack(spacing: 6) {
            Text(model.area?.name ?? "Map").font(.figure(36)).lineLimit(1).minimumScaleFactor(0.5)
            Spacer()
            ForEach(labels, id: \.self) { label in
                let on = !hidden.contains(label)
                let color = PisteDifficulty.allCases.first { $0.label == label }!.color
                Button(label) {
                    if on { hidden.insert(label) } else { hidden.remove(label) }
                }
                .font(.subheadline.bold())
                .foregroundStyle(on ? Color.white : Palette.muted)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(on ? color : .white, in: .capsule)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Palette.snow.opacity(0.92))
    }

    private var sheet: some View {
        VStack(alignment: .trailing, spacing: 12) {
            HStack(spacing: 8) {
                Button { model.showsFriends = true } label: {
                    Label(model.friends.people.isEmpty ? "Friends" : "\(model.friends.people.count)", systemImage: "person.2.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(.white, in: .capsule)
                }
                .accessibilityLabel(model.friends.people.isEmpty ? "Friends" : "\(model.friends.people.count) friends on the mountain")
                if model.isRecording {
                    Button { model.showsLive = true } label: {
                        Text(recordingText)
                            .font(.subheadline.bold())
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(Palette.marker, in: .capsule)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.trailing, 16)
            VStack(alignment: .leading, spacing: 10) {
                if let friend {
                    FriendDetails(friend: friend)
                } else if let selected {
                    details(selected)
                } else if model.loadingArea {
                    Text("Loading pistes").font(.headline)
                } else {
                    Text("No pistes here yet").font(.headline)
                    Text("They load when you are near a ski area and have signal, and then stay on your iPhone.")
                        .foregroundStyle(Palette.muted)
                }
                Text("Piste data © OpenStreetMap contributors").font(.caption2).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                    .fill(.white)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private var recordingText: String {
        guard let live = model.live else { return "" }
        switch live.phase {
        case .lift: return live.minutesToTop.map { "On the lift, \($0) min" } ?? "On the lift"
        case .run: return "Skiing"
        case .waiting: return "Recording"
        }
    }

    private func details(_ tag: PisteTag) -> some View {
        let units = Units.current
        let length = (model.area?.pistes ?? []).filter { $0.tag == tag }.reduce(0) { $0 + Polyline.length($1.line) }
        let runs = model.days.flatMap(\.runs).filter { $0.piste == tag }
        return HStack(spacing: 14) {
            PisteBadge(tag: tag, size: 52)
            VStack(alignment: .leading, spacing: 0) {
                Text(tag.title).font(.figure(32)).lineLimit(1).minimumScaleFactor(0.6)
                Text([tag.difficulty?.label, units.lengthText(length)].compactMap { $0 }.joined(separator: ", "))
                    .foregroundStyle(Palette.muted)
                Text(runs.isEmpty
                    ? "Not skied yet"
                    : "Skied \(runs.count == 1 ? "once" : "\(runs.count) times"), top \(units.speedText(runs.map(\.topSpeed).max() ?? 0))")
                    .fontWeight(.semibold)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
