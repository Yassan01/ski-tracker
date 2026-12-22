import MapKit
import SkiCore
import SwiftUI

/// All runs of a day on the map, with photos where they were taken.
struct DayMap: View {
    var lines: [RunLine]
    var photos: [PhotoSpot]
    var moves = true
    var open: (PhotoSpot) -> Void = { _ in }
    /// Photos closer together than this, in meters, share a pin. It follows the zoom.
    @State private var reach = 250.0

    var body: some View {
        Map(interactionModes: moves ? [.pan, .zoom] : []) {
            ForEach(lines) { run in
                MapPolyline(coordinates: run.line.map(\.map))
                    .stroke(run.color, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            ForEach(PhotoSpot.groups(photos, within: reach)) { group in
                Annotation("Photo", coordinate: group.place.map) {
                    Button { open(group.photos[0]) } label: { PhotoPin(group: group) }.buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .onMapCameraChange(frequency: .onEnd) { reach = $0.region.span.latitudeDelta * 111_320 / 9 }
    }
}

struct DayMapScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var day: SkiDay
    var lines: [RunLine]
    var photos: [PhotoSpot]
    @State private var opened: PhotoSpot?

    var body: some View {
        DayMap(lines: lines, photos: photos) { opened = $0 }
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                    .frame(width: 44, height: 44)
                    .background(.white, in: .circle)
                    .buttonStyle(.plain)
                    .padding(16)
            }
            .fullScreenCover(item: $opened) { PhotoViewer(photos: photos, day: day, selected: $0.id) }
            .task {
                guard model.demoScreen == "viewer" else { return }
                try? await Task.sleep(for: .seconds(1))
                opened = photos.first
            }
    }
}
