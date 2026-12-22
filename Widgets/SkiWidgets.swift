import ActivityKit
import SkiCore
import SwiftUI
import WidgetKit

@main
struct SkiWidgets: WidgetBundle {
    var body: some Widget { SkiLiveActivity() }
}

struct SkiLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SkiActivity.self) { context in
            LockScreenCard(state: context.state, lastLift: context.attributes.lastLift)
                .activityBackgroundTint(context.state.background)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if context.state.phase == .run {
                        PisteBadge(tag: context.state.piste, size: 40)
                    } else {
                        PhaseIcon(onLift: context.state.phase == .lift, size: 36)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.figure).font(.figure(40))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.detail)
                }
            } compactLeading: {
                if context.state.phase == .run {
                    PisteBadge(tag: context.state.piste, size: 24)
                } else {
                    PhaseIcon(onLift: context.state.phase == .lift, size: 22).foregroundStyle(.white)
                }
            } compactTrailing: {
                Text(context.state.figure).font(.figure(20))
            } minimal: {
                Text(context.state.figure).font(.figure(18))
            }
        }
    }
}

private extension SkiActivity.ContentState {
    var background: Color { phase == .run ? piste.color : Palette.ink }

    var title: String {
        switch phase {
        case .run: piste.title
        case .lift: lift ?? "On the lift"
        case .waiting: "Recording"
        }
    }

    var figure: String {
        switch phase {
        case .run: "\(Units.current.speed(speed))"
        case .lift: minutesToTop.map(String.init) ?? "\(runs)"
        case .waiting: "\(runs)"
        }
    }

    var unit: String {
        switch phase {
        case .run: Units.current.speedUnit
        case .lift where minutesToTop != nil: "min"
        default: runs == 1 ? "run" : "runs"
        }
    }

    var detail: String {
        phase == .run ? "\(Units.current.heightText(drop)) drop" : "\(Units.current.heightText(totalDrop)) down today"
    }

    var subtitle: String { phase == .run ? "Run \(runNumber) today" : runs == 1 ? "1 run today" : "\(runs) runs today" }
}

struct LockScreenCard: View {
    var state: SkiActivity.ContentState
    var lastLift: Date

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                if state.phase == .run {
                    PisteBadge(tag: state.piste, size: 50, inverted: true)
                } else {
                    PhaseIcon(onLift: state.phase == .lift, size: 32)
                        .foregroundStyle(Palette.ink)
                        .frame(width: 50, height: 50)
                        .background(.white, in: .rect(cornerRadius: 12))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(state.title).font(.figure(32)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(state.subtitle)
                }
                Spacer()
                HStack(alignment: .lastTextBaseline, spacing: 5) {
                    Text(state.figure).font(.figure(68)).padding(.vertical, -12)
                    Text(state.unit).bold()
                }
            }
            Rectangle().fill(.white.opacity(0.4)).frame(height: 1)
            HStack {
                Text(state.detail)
                Spacer()
                Text("Last lift up \(lastLift.formatted(date: .omitted, time: .shortened))")
            }
            .fontWeight(.semibold)
        }
        .foregroundStyle(.white)
        .padding(18)
    }
}
