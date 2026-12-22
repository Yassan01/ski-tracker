import SkiCore
import SwiftUI

/// The screen while recording. It switches between skiing and lift by itself.
struct LiveView: View {
    @Environment(AppModel.self) private var model
    @State private var asksToEnd = false

    var body: some View {
        Group {
            if let live = model.live {
                if live.phase == .run {
                    SkiingView(live: live, buttons: buttons)
                } else {
                    LiftView(live: live, lastLift: model.lastLift.time(on: Date()), buttons: buttons)
                }
            } else {
                Palette.snow
            }
        }
        .animation(.easeInOut(duration: 0.4), value: model.live?.phase)
        // White clock and battery on the piste color.
        .preferredColorScheme(model.live?.phase == .run ? .dark : .light)
        .confirmationDialog("End the day?", isPresented: $asksToEnd, titleVisibility: .visible) {
            Button("End and save") { model.end() }
            Button("Keep skiing", role: .cancel) {}
        }
    }

    private var buttons: LiveButtons {
        LiveButtons(
            map: {
                model.tab = .map
                model.showsLive = false
            },
            end: { asksToEnd = true }
        )
    }
}

struct LiveButtons: View {
    var map: () -> Void
    var end: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: map) { label("Map", Palette.ink, .white) }
            Button(action: end) { label("End day", .white, Palette.ink) }
        }
        .buttonStyle(.plain)
    }

    private func label(_ text: String, _ ink: Color, _ fill: Color) -> some View {
        Text(text)
            .font(.title3.bold())
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(fill, in: .rect(cornerRadius: 24))
    }
}

struct SkiingView: View {
    var live: LiveState
    var buttons: LiveButtons
    private let units = Units.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                PisteBadge(tag: live.piste, size: 68, inverted: true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(live.piste.title)
                        .font(.figure(42))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(subtitle)
                }
            }
            Spacer()
            Text("\(units.speed(live.speed))")
                .font(.figure(330))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: live.speed))
                .padding(.vertical, -58)
                .animation(.snappy, value: units.speed(live.speed))
                .accessibilityLabel("Speed \(units.speedText(live.speed))")
            HStack {
                Text(units.speedUnit)
                Spacer()
                Text("Top \(units.speed(live.top))")
            }
            .font(.title2.bold())
            Spacer()
            HStack(alignment: .top) {
                stat(units.heightText(live.drop), "Drop")
                stat(units.lengthText(live.length), "Distance")
                stat("\(Int(live.slope.rounded()))°", "Slope")
            }
            .padding(.bottom, 28)
            buttons
        }
        .padding(20)
        .foregroundStyle(.white)
        .background {
            ZStack {
                live.piste.color
                SlopeWedge(degrees: live.slope)
                    .fill(live.piste.deep)
                    .animation(.easeInOut(duration: 0.9), value: live.slope)
            }
            .ignoresSafeArea()
        }
    }

    private var subtitle: String {
        if let color = live.piste?.difficulty?.label { return "\(color) piste, run \(live.runNumber) today" }
        return "Run \(live.runNumber) today"
    }

    private func stat(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.figure(42)).lineLimit(1).minimumScaleFactor(0.6)
            Text(name)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct LiftView: View {
    var live: LiveState
    var lastLift: Date
    var buttons: LiveButtons
    private let units = Units.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                PhaseIcon(onLift: live.phase == .lift, size: 42)
                    .foregroundStyle(.white)
                    .frame(width: 68, height: 68)
                    .background(Palette.ink, in: .rect(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 0) {
                    Text(live.phase == .lift ? live.lift ?? "On the lift" : live.resort ?? "Recording")
                        .font(.figure(42))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("Recording since \(live.started.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            headline
            Spacer()
            if let run = live.lastRun {
                Rectangle().frame(height: 2)
                lastRun(run).padding(.vertical, 16)
            }
            Rectangle().frame(height: 2)
            VStack(alignment: .leading, spacing: 4) {
                Text("Today so far").font(.title3.bold())
                HStack {
                    Text(live.runs == 1 ? "1 run" : "\(live.runs) runs")
                    Spacer()
                    Text("\(units.heightText(live.totalDrop)) down")
                    Spacer()
                    Text(units.lengthText(live.totalLength))
                }
                .font(.figure(32))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .padding(.vertical, 16)
            LastLiftBar(time: lastLift).padding(.bottom, 20)
            buttons
        }
        .padding(20)
        .foregroundStyle(Palette.ink)
        .background(Palette.snow)
    }

    @ViewBuilder private var headline: some View {
        if live.phase == .lift, let minutes = live.minutesToTop {
            HStack(alignment: .lastTextBaseline, spacing: 14) {
                Text("\(minutes)")
                    .font(.figure(190))
                    .contentTransition(.numericText(value: Double(minutes)))
                    .padding(.vertical, -34)
                Text(minutes == 1 ? "minute\nto the top" : "minutes\nto the top").font(.title2.bold())
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(live.phase == .lift ? "Going up" : live.runs == 0 ? "Ready when you are" : "Taking a break")
                .font(.figure(72))
                .minimumScaleFactor(0.6)
        }
    }

    private func lastRun(_ run: Run) -> some View {
        let best = live.attempts.map(\.topSpeed).max() ?? run.topSpeed
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PisteBadge(tag: run.piste)
                Text(live.lastRunIsFastest ? "Your fastest \(run.piste.title) today" : "Run \(run.number), \(run.piste.title)")
                    .font(.title3.bold())
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if live.attempts.count > 1 {
                ForEach(live.attempts.suffix(3), id: \.number) { attempt in
                    HStack(spacing: 10) {
                        Text("Run \(attempt.number)")
                            .foregroundStyle(Palette.muted)
                            .frame(width: 58, alignment: .leading)
                        GeometryReader { box in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(attempt.number == run.number ? run.piste.color : Palette.line)
                                .frame(width: box.size.width * attempt.topSpeed / max(best, 1))
                        }
                        .frame(height: 18)
                        Text(units.speedText(attempt.topSpeed)).font(.figure(26))
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                HStack {
                    Text(units.speedText(run.topSpeed))
                    Spacer()
                    Text(units.heightText(run.drop))
                    Spacer()
                    Text(units.lengthText(run.length))
                }
                .font(.figure(32))
            }
        }
    }
}

struct LastLiftBar: View {
    var time: Date

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack {
                Text("Last lift up \(time.formatted(date: .omitted, time: .shortened))").bold()
                Spacer()
                Text(remaining(from: context.date))
            }
            .font(.body)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .foregroundStyle(Palette.ink)
            .background(Palette.marker, in: .rect(cornerRadius: 20))
        }
    }

    private func remaining(from now: Date) -> String {
        let minutes = Int((time.timeIntervalSince(now) / 60).rounded())
        if minutes <= 0 { return "closed" }
        return minutes < 60 ? "in \(minutes) min" : "in \(minutes / 60) h \(minutes % 60) min"
    }
}
