import ActivityKit
import CoreLocation
import SkiCore
import SwiftUI
import UserNotifications

@MainActor @Observable
final class AppModel {
    enum Tab { case today, map, season }

    var tab = Tab.today
    var showsLive = false
    var showsFriends = false
    var notice: String?
    /// The day opened from the Today or Season tab.
    var todayPath: [SkiDay] = []
    var seasonPath: [SkiDay] = []

    private(set) var days: [SkiDay] = []
    private(set) var area: SkiArea?
    private(set) var loadingArea = false
    private(set) var watchReady = false
    /// Only set when the app was installed from Xcode.
    private(set) var worksUntil = InstallPermit.expiry()
    /// Set while this phone is recording.
    private(set) var own: LiveState?
    /// Set while the watch is recording.
    private(set) var remote: LiveState?

    var lastLift = LastLift() { didSet { lastLiftChanged() } }
    var care = SkiCare() { didSet { store.store(care, "care") } }

    let store: DayStore
    let friends: FriendsModel
    let isDemo: Bool
    private let sensors = SkiSensors()
    private let link = DeviceLink()
    private var engine: SkiEngine?
    private var activity: Activity<SkiActivity>?
    private var lastCheckpoint = Date.distantPast
    private var lastActivityUpdate = Date.distantPast

    var live: LiveState? {
        if let own { return own }
        // A watch that went silent shouldn't block starting on the phone.
        guard let remote, Date().timeIntervalSince(remote.updated) < 180 else { return nil }
        return remote
    }
    var isRecording: Bool { live != nil }

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "-demo"), i + 1 < arguments.count {
            isDemo = true
            store = DayStore(folder: .temporaryDirectory.appending(path: "Demo"))
            friends = FriendsModel(store: store)
            showDemo(arguments[i + 1])
            return
        }
        isDemo = false
        store = DayStore()
        friends = FriendsModel(store: store)
        days = store.days()
        area = store.area()
        care = store.load(SkiCare.self, "care") ?? SkiCare()
        lastLift = store.load(LastLift.self, "lastLift") ?? LastLift()
        recover()
        connect()
        // Left over if the app was closed before the server could be told.
        if friends.group?.isVisible == true { friends.stop() }
        if sensors.permission == .authorizedWhenInUse || sensors.permission == .authorizedAlways { findArea() }
    }

    // MARK: Recording

    func start() {
        guard !isRecording else { showsLive = true; return }
        switch sensors.permission {
        case .denied, .restricted:
            notice = "Ski Tracker needs your location to record. You can turn it on in Settings, under Privacy, Location Services."
            return
        default: break
        }
        let engine = SkiEngine(started: Date(), area: area)
        self.engine = engine
        own = engine.live
        sensors.onPoint = { [weak self] point in self?.add(point) }
        sensors.start()
        startActivity(engine.live)
        scheduleWarning()
        showsLive = true
    }

    func end() {
        if own == nil, remote != nil {
            link.askToEnd()
            showsLive = false
            return
        }
        guard let engine else { return }
        sensors.stop()
        self.engine = nil
        own = nil
        showsLive = false
        link.sendStopped()
        friends.stop()
        endActivity()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        guard let day = engine.finish() else {
            store.clearCheckpoint()
            notice = "No runs were found, so there is nothing to save."
            return
        }
        keep(day, track: engine.points)
        store.clearCheckpoint()
        tab = .today
        todayPath = [day]
    }

    private func add(_ point: TrackPoint) {
        guard let engine else { return }
        if engine.area == nil, area == nil, engine.points.isEmpty { findArea(at: point.coordinate) }
        engine.add(point)
        own = engine.live
        link.send(engine.live)
        friends.share(engine.live)
        updateActivity(engine.live)
        if point.time.timeIntervalSince(lastCheckpoint) > 30 {
            lastCheckpoint = point.time
            store.checkpoint(engine.points)
        }
    }

    private func keep(_ day: SkiDay, track: [TrackPoint]) {
        do {
            try store.save(day, track: track)
            days.removeAll { $0.id == day.id }
            days.append(day)
            days.sort { $0.start > $1.start }
        } catch {
            notice = "The day could not be saved. Check that your iPhone has free storage."
        }
    }

    func delete(_ day: SkiDay) {
        store.delete(day.id)
        days.removeAll { $0.id == day.id }
    }

    /// Saves a day that was cut off, for example by an empty battery.
    private func recover() {
        guard let points = store.unfinished() else { return }
        if let first = points.first {
            let engine = SkiEngine(started: first.time, area: area)
            engine.replay(points)
            if let day = engine.finish() {
                keep(day, track: engine.points)
                notice = "Recording stopped unexpectedly. Everything up to that point is saved."
            }
        }
        store.clearCheckpoint()
    }

    // MARK: Watch

    private func connect() {
        link.onChange = { [weak self] in
            guard let self else { return }
            watchReady = link.paired
            if watchReady { link.send(lastLift) }
        }
        link.onLive = { [weak self] live in
            guard let self else { return }
            if live != nil, remote == nil, own == nil { showsLive = true }
            if live == nil { showsLive = own != nil }
            remote = live
            // The watch has no friends of its own, so the phone passes its position on.
            if own == nil {
                if let live { friends.share(live) } else { friends.stop() }
            }
        }
        link.onEnd = { [weak self] in self?.end() }
        link.onDay = { [weak self] package in
            guard let self else { return }
            remote = nil
            showsLive = own != nil
            if own == nil { friends.stop() }
            keep(package.day, track: package.track)
        }
        link.activate()
    }

    // MARK: Friends

    /// Handles a tapped invite link.
    func open(_ url: URL) {
        friends.open(url.absoluteString)
        guard showsLive else { showsFriends = true; return }
        showsLive = false
        Task {
            // The live screen has to be gone before another one can open.
            try? await Task.sleep(for: .milliseconds(700))
            showsFriends = true
        }
    }

    // MARK: Pistes

    private func findArea() {
        sensors.whereAmI { [weak self] spot in
            self?.findArea(at: Coordinate(spot.coordinate.latitude, spot.coordinate.longitude))
        }
    }

    func findArea(at place: Coordinate) {
        let age = area.map { Date().timeIntervalSince($0.fetched) } ?? .infinity
        if let area, area.bounds.contains(place), age < 14 * 86_400 { return }
        guard !loadingArea else { return }
        loadingArea = true
        Task {
            defer { loadingArea = false }
            guard let found = try? await PisteService.load(near: place) else { return }
            area = found
            engine?.area = found
            store.save(found)
            link.send(areaFile: store.areaFile)
        }
    }

    // MARK: Last lift

    private func lastLiftChanged() {
        store.store(lastLift, "lastLift")
        link.send(lastLift)
        if own != nil { scheduleWarning() }
    }

    private func scheduleWarning() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let time = lastLift.warning(on: Date())
        guard !isDemo, lastLift.warns, time > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = "Last lift in \(lastLift.warnMinutes) minutes"
        content.body = "It goes up at \(lastLift.time(on: Date()).formatted(date: .omitted, time: .shortened))."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: time)
        let request = UNNotificationRequest(identifier: "last-lift", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            try? await center.add(request)
        }
    }

    // MARK: Lock Screen

    private func startActivity(_ live: LiveState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(
            attributes: SkiActivity(lastLift: lastLift.time(on: Date())),
            content: ActivityContent(state: .init(live), staleDate: nil)
        )
    }

    private func updateActivity(_ live: LiveState) {
        guard let activity else { return }
        let changed = activity.content.state.phase != live.phase
        guard changed || live.updated.timeIntervalSince(lastActivityUpdate) >= 3 else { return }
        lastActivityUpdate = live.updated
        Task { await activity.update(ActivityContent(state: .init(live), staleDate: Date().addingTimeInterval(300))) }
    }

    private func endActivity() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    // MARK: Demo

    /// Fills the app with the made-up resort, for screenshots: `-demo today`, `expiring`, `run`, `lift`, `day`, `track`,
    /// `map`, `season`, `card`, `share` or `photos`. `friends` and `group` need a friends server on port 8787 of the
    /// same computer. `record` presses Start for real.
    private func showDemo(_ screen: String) {
        demoScreen = screen
        let today = Date()
        area = Demo.area
        watchReady = true
        worksUntil = today + (screen == "expiring" ? 1 : 6) * 86_400
        lastLift.hour = 15
        lastLift.minute = 45
        for back in [2, 10, 16] {
            let (day, track) = Demo.day(on: Calendar.current.date(byAdding: .day, value: -back, to: today)!)
            keep(day, track: track)
        }
        care.waxed = Calendar.current.date(byAdding: .day, value: -30, to: today)
        care.edged = Calendar.current.date(byAdding: .day, value: -12, to: today)
        switch screen {
        case "run", "lift":
            let engine = Demo.engine(on: today, until: screen == "run" ? 726 : 794)
            own = engine.live
            showsLive = true
            startActivity(engine.live)
        case "record":
            start()
        case "card":
            showsCards = true
        case "share":
            todayPath = [days[0]]
        case "photos", "photocard", "viewer":
            #if targetEnvironment(simulator)
            Task {
                await DayPhotos.addSamples(to: days[0], track: store.track(for: days[0].id))
                todayPath = [days[0]]
            }
            #endif
        case "friends", "group":
            let live = Demo.engine(on: today, until: 794).live
            own = live
            tab = .map
            Task {
                await friends.showDemo(on: URL(string: "http://localhost:8787")!, live: live)
                if screen == "group" { showsFriends = true } else { friends.selected = friends.people.first?.id }
            }
        case "map":
            own = Demo.engine(on: today, until: 794).live
            tab = .map
        case "season":
            tab = .season
        case "day", "track":
            let (day, track) = Demo.day(on: today)
            keep(day, track: track)
            todayPath = [day]
            opensRun = screen == "track" ? 5 : nil
        default: break
        }
    }

    private(set) var demoScreen: String?
    private(set) var showsCards = false
    /// Lets the screenshot run open a run directly.
    private(set) var opensRun: Int?
}
