import ActivityKit
import Foundation
import SkiCore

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
