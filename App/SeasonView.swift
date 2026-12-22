import SkiCore
import SwiftUI

struct SeasonView: View {
    @Environment(AppModel.self) private var model
    private let units = Units.current

    var body: some View {
        @Bindable var model = model
        let season = Season(containing: Date(), from: model.days)
        NavigationStack(path: $model.seasonPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    totals(season)
                    days(season)
                    skis
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Palette.snow)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SkiDay.self) { DayView(day: $0) }
        }
    }

    private func totals(_ season: Season) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Season \(season.title)").foregroundStyle(Palette.muted)
            Text("\(units.heightText(season.drop)) down")
                .font(.figure(68))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.vertical, -6)
            HStack {
                Text(season.days.count == 1 ? "1 day" : "\(season.days.count) days")
                Spacer()
                Text(season.runs == 1 ? "1 run" : "\(season.runs) runs")
                Spacer()
                Text(units.lengthText(season.length))
                Spacer()
                Text("Top \(units.speed(season.topSpeed))")
            }
            .font(.figure(30))
        }
    }

    private func days(_ season: Season) -> some View {
        let most = season.days.map(\.drop).max() ?? 1
        return VStack(alignment: .leading, spacing: 4) {
            Rectangle().frame(height: 2)
            Text("Days").font(.title3.bold()).padding(.vertical, 6)
            if season.days.isEmpty {
                Text("Your ski days show up here once you've recorded one.").foregroundStyle(Palette.muted)
            }
            ForEach(season.days) { day in
                NavigationLink(value: day) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(day.start, format: .dateTime.day().month(.abbreviated)).font(.headline)
                            Text(day.resort ?? "No name").font(.subheadline).foregroundStyle(Palette.muted)
                        }
                        .lineLimit(1)
                        .frame(width: 96, alignment: .leading)
                        GeometryReader { box in
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Calendar.current.isDateInToday(day.start) ? Palette.marker : Palette.line)
                                .frame(width: box.size.width * day.drop / max(most, 1))
                        }
                        .frame(height: 22)
                        Text(units.heightText(day.drop)).font(.figure(28))
                    }
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var skis: some View {
        VStack(alignment: .leading, spacing: 4) {
            Rectangle().frame(height: 2)
            Text("My skis").font(.title3.bold()).padding(.vertical, 6)
            job("Wax", since: model.care.waxed) { model.care.waxed = Date() }
            job("Edges", since: model.care.edged) { model.care.edged = Date() }
        }
    }

    private func job(_ name: String, since date: Date?, done: @escaping () -> Void) -> some View {
        let count = SkiCare.skiDays(since: date, in: model.days)
        let due = (count ?? 0) >= model.care.remindAfter
        let text = switch count {
        case nil: "Not logged yet"
        case 0?: "Fresh"
        case 1?: "1 ski day ago"
        case let n?: "\(n) ski days ago\(due ? ", time to do it again" : "")"
        }
        return HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(due ? Palette.ink : Palette.muted).fontWeight(due ? .bold : .regular)
            }
            Spacer()
            Button("Done today", action: done)
                .font(.callout.bold())
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(.white, in: .capsule)
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) done today")
        }
        .frame(minHeight: 56)
    }
}
