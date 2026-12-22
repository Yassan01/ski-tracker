import SkiCore
import SwiftUI

@main
struct SkiTrackerWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup { WatchRoot().environment(model) }
    }
}

struct WatchRoot: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if let live = model.live {
                TabView(selection: $model.page) {
                    Group {
                        if live.phase == .run { WatchSkiing(live: live) } else { WatchLift(live: live) }
                    }
                    .tag(0)
                    WatchControls(live: live).tag(1)
                }
                .tabViewStyle(.verticalPage)
            } else {
                WatchStart()
            }
        }
        .onAppear { ScreenshotSignal.send() }
        .fullScreenCover(isPresented: $model.warnsLastLift) {
            WatchWarning(lastLift: model.lastLift, lift: model.live?.lift)
        }
        .alert(model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") {}
        }
    }
}

struct WatchStart: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(model.area?.name ?? "Ski Tracker").font(.figure(26)).lineLimit(1).minimumScaleFactor(0.5)
                Group {
                    if let end = model.worksUntil, end < Date() + 2 * 86_400 {
                        Text("Renew: works until \(end.formatted(.dateTime.weekday().hour().minute()))").foregroundStyle(Palette.marker)
                    } else {
                        Text("Last lift up \(model.lastLift.time(on: Date()).formatted(date: .omitted, time: .shortened))").foregroundStyle(.secondary)
                    }
                }
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 10)
            Button { model.start() } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Ridge()
                        .stroke(style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .frame(maxWidth: 96, maxHeight: 38)
                    Spacer(minLength: 0)
                    Text("Start").font(.figure(58)).padding(.vertical, -8)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .foregroundStyle(Palette.ink)
                .background(Palette.marker, in: .rect(cornerRadius: 30))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
    }
}

struct WatchSkiing: View {
    var live: LiveState
    private let units = Units.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                PisteBadge(tag: live.piste, size: 30)
                Text(live.piste.title).font(.figure(24)).lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text("\(units.speed(live.speed))")
                    .font(.figure(128))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.vertical, -22)
                    .contentTransition(.numericText(value: live.speed))
                Text(units.speedUnit).font(.headline)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack {
                Text(units.heightText(live.drop))
                Spacer()
                Text("\(Int(live.slope.rounded()))°")
            }
            .font(.figure(26))
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            SlopeWedge(degrees: live.slope, level: 0.86)
                .fill(live.piste?.difficulty == .advanced || live.piste?.difficulty == .expert ? Color(hex: 0x3A4653) : live.piste.color)
                .animation(.easeInOut(duration: 0.9), value: live.slope)
                .ignoresSafeArea()
        }
    }
}

struct WatchLift: View {
    var live: LiveState
    private let units = Units.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let run = live.lastRun {
                HStack(spacing: 7) {
                    PisteBadge(tag: run.piste, size: 30)
                    VStack(alignment: .leading, spacing: -2) {
                        Text(live.lastRunIsFastest ? "Fastest today" : run.piste.title).font(.headline).lineLimit(1)
                        Text("Run \(run.number)").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text("\(units.speed(run.topSpeed))")
                        .font(.figure(84))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .layoutPriority(1)
                        .padding(.vertical, -14)
                    Text("\(units.speedUnit)\ntop").font(.headline).fixedSize()
                }
                Spacer(minLength: 0)
                HStack {
                    Text(units.heightText(run.drop))
                    Spacer()
                    Text(units.lengthText(run.length))
                }
                .font(.figure(26))
            } else {
                Spacer(minLength: 0)
                Text(live.phase == .lift ? "Going up" : "Ready when you are").font(.figure(44)).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            }
            Rectangle().fill(.white.opacity(0.3)).frame(height: 1).padding(.vertical, 5)
            Label { Text(status) } icon: { PhaseIcon(onLift: live.phase == .lift, size: 20) }
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var status: String {
        guard live.phase == .lift else { return "Recording" }
        if let minutes = live.minutesToTop { return "\(minutes) min to the top" }
        return live.lift ?? "On the lift"
    }
}

struct WatchControls: View {
    @Environment(WatchModel.self) private var model
    @State private var asksToEnd = false
    var live: LiveState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(Units.current.heightText(live.totalDrop)), \(live.runs == 1 ? "1 run" : "\(live.runs) runs")")
                .font(.figure(26))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 10)
            button("Keep skiing", "play.fill", Palette.ink, .white) { model.page = 0 }
            button("End day", "stop.fill", .white, Color(hex: 0x303B46)) { asksToEnd = true }
        }
        .padding(.horizontal, 6)
        .confirmationDialog("End the day?", isPresented: $asksToEnd, titleVisibility: .visible) {
            Button("End and save") { model.end() }
            Button("Keep skiing", role: .cancel) {}
        }
    }

    private func button(_ title: String, _ symbol: String, _ ink: Color, _ fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.title3.bold())
                .foregroundStyle(ink)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(fill, in: .rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
    }
}

struct WatchWarning: View {
    @Environment(\.dismiss) private var dismiss
    var lastLift: LastLift
    var lift: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Last lift up in").font(.headline)
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text("\(lastLift.warnMinutes)").font(.figure(92)).lineLimit(1).minimumScaleFactor(0.5).padding(.vertical, -14)
                Text("min").font(.title3.bold())
            }
            Text(lastLift.time(on: Date()).formatted(date: .omitted, time: .shortened)).font(.headline)
            Spacer(minLength: 6)
            Button { dismiss() } label: {
                Text("OK")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Palette.ink, in: .capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Palette.marker.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}
