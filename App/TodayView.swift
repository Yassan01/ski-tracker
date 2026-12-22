import SkiCore
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var editsLastLift = false

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.todayPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    startButton
                    lastLift
                    if let day = model.days.first { lastDay(day) }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Palette.snow)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SkiDay.self) { DayView(day: $0) }
            .sheet(isPresented: $editsLastLift) { LastLiftSheet() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Date(), format: .dateTime.weekday(.wide).day().month(.wide))
                .foregroundStyle(Palette.muted)
            Text(model.area?.name ?? "Ski Tracker")
                .font(.figure(52))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            HStack(spacing: 18) {
                if model.watchReady { Label("Watch ready", systemImage: "applewatch") }
                if model.loadingArea {
                    Label("Loading pistes", systemImage: "arrow.down.circle")
                } else if let area = model.area, !area.pistes.isEmpty {
                    Label("Pistes saved offline", systemImage: "checkmark.circle")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Palette.muted)
            if let end = model.worksUntil, end < Date() + 14 * 86_400 {
                let soon = end < Date() + 2 * 86_400
                Label(
                    soon ? "Renew soon: works until \(end.formatted(.dateTime.weekday().hour().minute()))"
                        : "Works until \(end.formatted(.dateTime.weekday().day().month().hour().minute()))",
                    systemImage: soon ? "exclamationmark.triangle.fill" : "clock"
                )
                .font(.subheadline.weight(soon ? .bold : .regular))
                .foregroundStyle(soon ? Palette.ink : Palette.muted)
            }
        }
    }

    private var startButton: some View {
        Button { model.start() } label: {
            VStack(alignment: .leading, spacing: 0) {
                Ridge()
                    .stroke(style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .frame(height: 84)
                    .padding(.top, 4)
                Spacer(minLength: 24)
                Text(model.isRecording ? "Recording" : "Start")
                    .font(.figure(84))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.vertical, -10)
                Text(model.isRecording ? "Tap to see it live" : "Runs and lifts are detected for you")
                    .fontWeight(.semibold)
            }
            .padding(22)
            .frame(maxWidth: .infinity, minHeight: 290, alignment: .leading)
            .foregroundStyle(Palette.ink)
            .background(Palette.marker, in: .rect(cornerRadius: 28))
        }
        .buttonStyle(.plain)
    }

    private var lastLift: some View {
        @Bindable var model = model
        return HStack {
            Button { editsLastLift = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last lift up \(model.lastLift.time(on: Date()).formatted(date: .omitted, time: .shortened))")
                        .font(.headline)
                    Text(model.lastLift.warns ? "Warns you \(model.lastLift.warnMinutes) minutes before" : "No warning set")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Changes the time")
            Toggle("Warn me before the last lift", isOn: $model.lastLift.warns)
                .labelsHidden()
                .tint(Palette.ink)
        }
    }

    private func lastDay(_ day: SkiDay) -> some View {
        NavigationLink(value: day) {
            VStack(alignment: .leading, spacing: 10) {
                Rectangle().fill(Palette.ink).frame(height: 2)
                HStack {
                    Text("Last day out").fontWeight(.bold)
                    Spacer()
                    Text(day.start, format: .dateTime.weekday(.wide).day().month(.wide))
                        .foregroundStyle(Palette.muted)
                }
                DayProfile(day: day, colored: false).frame(height: 58)
                HStack {
                    Text("\(Units.current.heightText(day.drop)) down")
                    Spacer()
                    Text(day.runs.count == 1 ? "1 run" : "\(day.runs.count) runs")
                    Spacer()
                    Text(Units.current.speedText(day.topSpeed))
                }
                .font(.figure(28))
            }
        }
        .buttonStyle(.plain)
    }
}

struct LastLiftSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                DatePicker("Last lift up", selection: Binding(
                    get: { model.lastLift.time(on: Date()) },
                    set: {
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                        model.lastLift.hour = parts.hour ?? 16
                        model.lastLift.minute = parts.minute ?? 0
                    }
                ), displayedComponents: .hourAndMinute)
                Toggle("Warn me", isOn: $model.lastLift.warns)
                if model.lastLift.warns {
                    Stepper("\(model.lastLift.warnMinutes) minutes before", value: $model.lastLift.warnMinutes, in: 10...90, step: 5)
                }
            }
            .navigationTitle("Last lift")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium])
    }
}
