import ActivityKit
import Foundation
import SkiCore
import SwiftUI

/// What the Lock Screen shows while a day is being recorded.
struct SkiActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: RunDetector.Phase
        var piste: PisteTag?
        var lift: String?
        var minutesToTop: Int?
        var speed: Double
        var drop: Double
        var runNumber: Int
        var runs: Int
        var totalDrop: Double

        init(_ live: LiveState) {
            phase = live.phase
            piste = live.piste
            lift = live.lift
            minutesToTop = live.minutesToTop
            speed = live.speed
            drop = live.drop
            runNumber = live.runNumber
            runs = live.runs
            totalDrop = live.totalDrop
        }
    }

    var lastLift: Date
}

extension SkiActivity.ContentState {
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
