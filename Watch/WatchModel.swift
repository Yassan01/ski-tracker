import HealthKit
import SkiCore
import SwiftUI
import WatchKit

@MainActor @Observable
final class WatchModel: NSObject {
    /// Set while this watch is recording.
    private(set) var own: LiveState?
    /// Set while the phone is recording.
    private(set) var remote: LiveState?
    private(set) var area: SkiArea?
    private(set) var lastLift = LastLift()
    var warnsLastLift = false
    var notice: String?
    /// Only set when the app was installed from Xcode.
    private(set) var worksUntil = InstallPermit.expiry()
    var page = 0

    var live: LiveState? { own ?? remote }

    @ObservationIgnored private let store: DayStore
    @ObservationIgnored private let sensors = SkiSensors()
    @ObservationIgnored private let link = DeviceLink()
    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var workout: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var engine: SkiEngine?
    @ObservationIgnored private var lastCheckpoint = Date.distantPast
    @ObservationIgnored private var warned = false
    @ObservationIgnored private var saidNoHealth = false

    override init() {
        let arguments = ProcessInfo.processInfo.arguments
        let demo = arguments.firstIndex(of: "-demo").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        store = demo == nil ? DayStore() : DayStore(folder: .temporaryDirectory.appending(path: "Demo"))
        super.init()
        if let demo {
            showDemo(demo)
            return
        }
        area = store.area()
        lastLift = store.load(LastLift.self, "lastLift") ?? LastLift()
        recover()
        connect()
    }

    // MARK: Recording

    func start() {
        guard live == nil else { return }
        if sensors.permission == .denied || sensors.permission == .restricted {
            notice = "Turn on location for Ski Tracker in the Watch settings to record."
            return
        }
        let engine = SkiEngine(started: Date(), area: area)
        self.engine = engine
        own = engine.live
        warned = false
        page = 0
        sensors.onPoint = { [weak self] point in self?.add(point) }
        sensors.start()
        startWorkout()
        WKInterfaceDevice.current().play(.start)
    }

    func end() {
        if own == nil, remote != nil {
            link.askToEnd()
            return
        }
        guard let engine else { return }
        sensors.stop()
        self.engine = nil
        own = nil
        endWorkout()
        link.sendStopped()
        WKInterfaceDevice.current().play(.stop)
        if let day = engine.finish() {
            keep(day, engine.points)
        } else {
            notice = "No runs were found, so there is nothing to save."
        }
        store.clearCheckpoint()
    }

    private func add(_ point: TrackPoint) {
        guard let engine else { return }
        let before = engine.live.phase
        engine.add(point)
        own = engine.live
        link.send(engine.live)
        if before == .run, engine.live.phase == .lift, engine.live.lastRunIsFastest {
            WKInterfaceDevice.current().play(.success)
        }
        let now = Date()
        if !warned, lastLift.warns, now >= lastLift.warning(on: now), now < lastLift.time(on: now) {
            warned = true
            warnsLastLift = true
            WKInterfaceDevice.current().play(.notification)
        }
        if now.timeIntervalSince(lastCheckpoint) > 60 {
            lastCheckpoint = now
            store.checkpoint(engine.points)
        }
    }

    /// Kept on the watch too, in case the phone is switched off or lost.
    private func keep(_ day: SkiDay, _ track: [TrackPoint]) {
        do {
            try store.save(day, track: track)
        } catch {
            notice = "The day could not be saved on the watch."
        }
        link.send(DayPackage(day: day, track: track))
    }

    private func recover() {
        guard let points = store.unfinished(), let first = points.first else { return }
        let engine = SkiEngine(started: first.time, area: area)
        engine.replay(points)
        if let day = engine.finish() { keep(day, engine.points) }
        store.clearCheckpoint()
    }

    // MARK: Workout

    /// The workout provides the heart rate and keeps the app running with the wrist down.
    /// If it can't start or is stopped, location keeps the recording going.
    private func startWorkout() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let rate = HKQuantityType(.heartRate)
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
        let read: Set<HKObjectType> = [rate, HKQuantityType(.activeEnergyBurned)]
        let settings = HKWorkoutConfiguration()
        settings.activityType = .downhillSkiing
        settings.locationType = .outdoor
        Task {
            do {
                try await health.requestAuthorization(toShare: share, read: read)
                guard engine != nil else { return }
                let session = try HKWorkoutSession(healthStore: health, configuration: settings)
                let builder = session.associatedWorkoutBuilder()
                builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: settings)
                builder.delegate = self
                session.delegate = self
                workout = session
                self.builder = builder
                session.startActivity(with: Date())
                try await builder.beginCollection(at: Date())
            } catch {
                losesHeartRate()
            }
        }
    }

    private func losesHeartRate() {
        sensors.heartRate = nil
        guard engine != nil, !saidNoHealth else { return }
        saidNoHealth = true
        notice = "Your heart rate isn't being recorded. Your runs and lifts still are."
    }

    private func endWorkout() {
        guard let workout, let builder else { return }
        self.workout = nil
        self.builder = nil
        workout.end()
        Task {
            try? await builder.endCollection(at: Date())
            _ = try? await builder.finishWorkout()
        }
    }

    // MARK: Phone

    private func connect() {
        link.onLive = { [weak self] in self?.remote = $0 }
        link.onEnd = { [weak self] in self?.end() }
        link.onArea = { [weak self] area in
            self?.area = area
            self?.engine?.area = area
            self?.store.save(area)
        }
        link.onLastLift = { [weak self] lift in
            self?.lastLift = lift
            self?.store.store(lift, "lastLift")
        }
        link.activate()
    }

    // MARK: Demo

    /// For screenshots: `-demo start`, `expiring`, `run`, `lift`, `warning` or `controls`. `record` presses Start for real.
    private func showDemo(_ screen: String) {
        area = Demo.area
        lastLift.hour = 15
        lastLift.minute = 45
        if screen == "expiring" { worksUntil = Date() + 86_400 }
        guard screen != "start", screen != "expiring" else { return }
        if screen == "record" { return start() }
        own = Demo.engine(on: Date(), until: screen == "run" ? 726 : 794).live
        warnsLastLift = screen == "warning"
        page = screen == "controls" ? 1 : 0
    }
}

extension WatchModel: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo to: HKWorkoutSessionState, from: HKWorkoutSessionState, date: Date) {}

    /// Also called when another app starts a workout, because the watch allows only one at a time.
    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.losesHeartRate() }
    }
}

extension WatchModel: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ builder: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        let rate = HKQuantityType(.heartRate)
        guard types.contains(rate) else { return }
        let value = builder.statistics(for: rate)?.mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
        Task { @MainActor in self.sensors.heartRate = value }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ builder: HKLiveWorkoutBuilder) {}
}
