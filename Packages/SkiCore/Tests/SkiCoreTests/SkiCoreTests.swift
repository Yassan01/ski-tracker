import XCTest
@testable import SkiCore

final class SkiCoreTests: XCTestCase {
    let morning = Date(timeIntervalSince1970: 1_797_900_000)
    let home = Coordinate(47.05, 11.45)

    /// Points one second apart. `heights` are meters, moving `speed` meters per second to the east.
    func track(_ heights: [Double], speed: Double = 10, wiggle: Double = 6) -> [TrackPoint] {
        heights.enumerated().map { i, h in
            TrackPoint(
                time: morning.addingTimeInterval(Double(i)),
                coordinate: home.moved(east: Double(i) * speed, north: wiggle * sin(Double(i) / 3)),
                altitude: h, speed: speed + (wiggle == 0 ? 0 : 5 * sin(Double(i) / 9))
            )
        }
    }

    func ramp(_ from: Double, _ to: Double, _ seconds: Int) -> [Double] {
        (0..<seconds).map { from + (to - from) * Double($0) / Double(seconds) }
    }

    func segments(_ points: [TrackPoint]) -> [RunDetector.Segment] {
        var detector = RunDetector()
        var seen: [TrackPoint] = []
        for p in points {
            seen.append(p)
            detector.advance(seen)
        }
        detector.finish(seen)
        return detector.segments
    }

    // MARK: Runs and lifts

    func testLiftThenRun() {
        let found = segments(track(ramp(1000, 1400, 200) + Array(repeating: 1400, count: 60) + ramp(1400, 1000, 100)))
        XCTAssertEqual(found.map(\.kind), [.lift, .run])
        // The minute at the top belongs to neither.
        XCTAssertEqual(Double(found[0].last), 200, accuracy: 3)
        XCTAssertEqual(Double(found[1].first), 260, accuracy: 3)
    }

    func testStopsAndShortClimbsDoNotSplitARun() {
        let heights = ramp(2000, 1800, 60) + Array(repeating: 1800, count: 240) + ramp(1800, 1812, 30) + ramp(1812, 1600, 60)
        XCTAssertEqual(segments(track(heights)).map(\.kind), [.run])
    }

    func testLongBreakSplitsARun() {
        let heights = ramp(2000, 1800, 60) + Array(repeating: 1800, count: 1200) + ramp(1800, 1600, 60)
        XCTAssertEqual(segments(track(heights)).map(\.kind), [.run, .run])
    }

    func testDipOnALiftDoesNotCountAsARun() {
        let heights = ramp(1000, 1300, 150) + ramp(1300, 1278, 12) + ramp(1278, 1600, 160)
        XCTAssertEqual(segments(track(heights)).map(\.kind), [.lift])
    }

    func testGondolaDownIsNotARun() {
        let found = segments(track(ramp(2000, 1500, 400), speed: 6, wiggle: 0))
        XCTAssertEqual(found.map(\.kind), [.lift])
    }

    func testNoisyGPSHeightStillFindsTheRun() {
        var random = SystemRandomNumberGenerator()
        let clean = ramp(1000, 1400, 240) + Array(repeating: 1400, count: 120) + ramp(1400, 1000, 120) + Array(repeating: 1000, count: 120)
        let noisy = clean.map { $0 + Double.random(in: -5...5, using: &random) }
        XCTAssertEqual(segments(track(noisy)).map(\.kind), [.lift, .run])
    }

    func testWalkingAroundTheVillageIsNothing() {
        XCTAssertEqual(segments(track(ramp(1000, 1012, 300) + ramp(1012, 1000, 300), speed: 1)), [])
    }

    // MARK: Numbers

    func testOneGPSJumpDoesNotSetTheTopSpeed() {
        var points = track(ramp(1400, 1000, 100))
        points[50].speed = 60
        XCTAssertLessThan(Track.topSpeed(points[...]), 16)
    }

    func testSlope() {
        // 10 m along and 5 m down each second is 26.6 degrees.
        let points = track(ramp(1500, 1000, 100), wiggle: 0)
        XCTAssertEqual(Track.slope(points[...]), 26.6, accuracy: 0.5)
    }

    func testStandingStillAddsNoDistance() {
        let points = (0..<600).map { i in
            TrackPoint(time: morning.addingTimeInterval(Double(i)), coordinate: home.moved(east: sin(Double(i)) * 2, north: cos(Double(i)) * 2), altitude: 1000, speed: 0)
        }
        XCTAssertEqual(Track.length(points[...]), 0)
    }

    func testBarometerWinsOverJumpyGPS() {
        var fuser = AltitudeFuser()
        var worst = 0.0
        for i in 0..<1200 {
            let truth = 1000 + Double(i) * 0.5
            let gps = truth + (i % 2 == 0 ? 8 : -8)
            let height = fuser.altitude(gps: gps, verticalAccuracy: 8, barometer: Double(i) * 0.5)
            if i > 60 { worst = max(worst, abs(height - truth)) }
        }
        XCTAssertLessThan(worst, 2)
    }

    // MARK: A whole day

    func testDemoDay() throws {
        let (day, track) = Demo.day(on: morning)
        XCTAssertEqual(day.runs.map { $0.piste?.ref }, ["4", "7", "2", "9", "7", "4", "1"])
        XCTAssertEqual(day.drop, 5 * 570 + 1030 + 1030, accuracy: 40)
        XCTAssertEqual(Units(metric: true).speed(day.topSpeed), 74)
        XCTAssertEqual(day.lifts.count, 7)
        XCTAssertLessThan(day.profile.count, 500)
        XCTAssertGreaterThan(track.count, 2000)
        for run in day.runs {
            XCTAssertGreaterThan(run.length, 1000)
            XCTAssertGreaterThan(run.steepest, 5)
            XCTAssertLessThan(run.steepest, 45)
        }
    }

    func testLiveStateWhileSkiing() {
        let live = Demo.engine(on: morning, until: 726).live
        XCTAssertEqual(live.phase, .run)
        XCTAssertEqual(live.piste?.name, "Nordhang")
        XCTAssertEqual(live.runNumber, 5)
        XCTAssertGreaterThan(live.speed, 10)
        XCTAssertGreaterThan(live.slope, 5)
    }

    func testLiveStateOnTheLift() throws {
        let live = Demo.engine(on: morning, until: 794).live
        XCTAssertEqual(live.phase, .lift)
        XCTAssertEqual(live.lift, "Nordbahn")
        XCTAssertEqual(try XCTUnwrap(live.minutesToTop), 4)
        XCTAssertEqual(live.attempts.map(\.number), [2, 5])
        XCTAssertTrue(live.lastRunIsFastest)
    }

    func testReplayEndsWhereLiveRecordingDoes() {
        for minute in [570.0, 726, 794, 1440] {
            let track = Demo.points(on: morning, until: minute)
            let live = SkiEngine(started: track[0].time, area: Demo.area)
            track.forEach(live.add)
            let replayed = SkiEngine(started: track[0].time, area: Demo.area)
            replayed.replay(track)
            XCTAssertEqual(live.live, replayed.live)
            XCTAssertEqual(live.runs, replayed.runs)
        }
    }

    func testDayAndTrackSurviveSaving() throws {
        let (day, track) = Demo.day(on: morning)
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(SkiDay.self, from: encoder.encode(day)).runs, day.runs)
        let saved = try decoder.decode([TrackPoint].self, from: encoder.encode(track))
        XCTAssertEqual(saved.count, track.count)
        XCTAssertLessThan(saved[500].coordinate.distance(to: track[500].coordinate), 0.2)
        XCTAssertEqual(saved[500].altitude, track[500].altitude, accuracy: 0.1)
    }

    // MARK: Map data

    func testOverpassAnswer() throws {
        let json = """
        {"elements":[
        {"type":"way","id":1,"tags":{"piste:type":"downhill","piste:difficulty":"intermediate","ref":"7","name":"Nordhang"},
         "geometry":[{"lat":47.05,"lon":11.45},{"lat":47.04,"lon":11.45}]},
        {"type":"way","id":2,"tags":{"aerialway":"gondola","name":"Talbahn"},
         "geometry":[{"lat":47.04,"lon":11.46},{"lat":47.05,"lon":11.46}]},
        {"type":"relation","id":3,"tags":{"landuse":"winter_sports","name":"Far away"},
         "bounds":{"minlat":47.2,"minlon":11.4,"maxlat":47.3,"maxlon":11.5}},
        {"type":"way","id":4,"tags":{"landuse":"winter_sports","name":"Weissjoch"},
         "bounds":{"minlat":47.0,"minlon":11.4,"maxlat":47.1,"maxlon":11.5}}
        ]}
        """
        let area = try Overpass.parse(Data(json.utf8), bounds: Overpass.bounds(around: home), near: home)
        XCTAssertEqual(area.name, "Weissjoch")
        XCTAssertEqual(area.lifts.map(\.name), ["Talbahn"])
        let found = area.piste(at: Coordinate(47.045, 11.4502))
        XCTAssertEqual(found?.tag, PisteTag(ref: "7", name: "Nordhang", difficulty: .intermediate))
        XCTAssertNil(area.piste(at: Coordinate(47.045, 11.455)))
    }

    func testHalfFinishedMapAnswersAreRejected() {
        let bounds = Overpass.bounds(around: home)
        let cutShort = #"{"elements":[],"remark":"runtime error: Query timed out in \"query\" at line 3 after 61 seconds."}"#
        XCTAssertThrowsError(try Overpass.parse(Data(cutShort.utf8), bounds: bounds, near: home)) { XCTAssertTrue($0 is Overpass.Incomplete) }
        XCTAssertThrowsError(try Overpass.parse(Data("<html>Error</html>".utf8), bounds: bounds, near: home))
        XCTAssertNoThrow(try Overpass.parse(Data(#"{"elements":[]}"#.utf8), bounds: bounds, near: home))
    }

    func testMapRequestHidesTheExactPosition() {
        let a = Overpass.bounds(around: Coordinate(47.0512, 11.4533))
        let b = Overpass.bounds(around: Coordinate(47.0899, 11.4711))
        XCTAssertEqual(a, b)
        XCTAssertTrue(a.contains(home))
    }

    // MARK: Photos

    func testPhotosLandOnTheTrack() {
        let (day, track) = Demo.day(on: morning)
        let run = day.runs[1]
        let onRun = track[(run.first + run.last) / 2], onLift = track[run.first - 100]
        func stamp(_ id: String, _ time: Date, _ place: Coordinate?) -> PhotoStamp { PhotoStamp(id: id, time: time, place: place) }
        let spots = PhotoSpot.find([
            stamp("run", onRun.time.addingTimeInterval(0.4), onRun.coordinate.moved(east: 80, north: 0)),
            stamp("lift", onLift.time, onLift.coordinate),
            stamp("sent by a friend", onRun.time, nil),
            stamp("somewhere else", onRun.time, onRun.coordinate.moved(east: 5000, north: 0)),
            stamp("before the day", track[0].time.addingTimeInterval(-600), track[0].coordinate)
        ], on: track, runs: day.runs)
        XCTAssertEqual(spots.map(\.id), ["lift", "run"])
        XCTAssertEqual(spots.map(\.run), [nil, 2])
        XCTAssertEqual(spots[1].place, onRun.coordinate)
        XCTAssertEqual(PhotoSpot.find([stamp("a", morning, home)], on: [], runs: []), [])
    }

    func testPhotosCloseTogetherShareAPin() {
        let spots = [0.0, 30, 400].map { PhotoSpot(id: "\($0)", time: morning, place: home.moved(east: $0, north: 0), run: 1) }
        XCTAssertEqual(PhotoSpot.groups(spots, within: 100).map { $0.photos.count }, [2, 1])
        XCTAssertEqual(PhotoSpot.groups(spots, within: 10).count, 3)
    }

    // MARK: Friends

    func testInviteLinksSurviveTheTrip() throws {
        let key = Data((0..<32).map { UInt8($0 * 8 &+ 3) })
        let invite = try XCTUnwrap(Invite(server: URL(string: "https://ski.example.com")!, key: key))
        XCTAssertEqual(invite.link.absoluteString, "https://ski.example.com/join#\(key.base64url)")
        XCTAssertEqual(Invite(invite.link.absoluteString), invite)
        XCTAssertEqual(Invite("  \(invite.link.absoluteString)\n"), invite)
        XCTAssertEqual(Invite("skitracker://join?server=https%3A%2F%2Fski.example.com&key=\(key.base64url)"), invite)
    }

    func testBadInvitesAreRefused() {
        let key = Data(repeating: 7, count: 32).base64url
        for text in ["", "hello", "https://ski.example.com/join", "https://ski.example.com/join#short", "https://ski.example.com/other#\(key)",
                     "http://ski.example.com/join#\(key)", "skitracker://join?server=http%3A%2F%2Fski.example.com&key=\(key)",
                     "skitracker://join?key=\(key)", "https://user:pass@ski.example.com/join#\(key)"] {
            XCTAssertNil(Invite(text), text)
        }
    }

    func testServerAddressesAreCleanedUp() {
        XCTAssertEqual(Invite.server(from: " Ski.Example.com/ ")?.absoluteString, "https://ski.example.com")
        XCTAssertEqual(Invite.server(from: "https://ski.example.com:8443/join")?.absoluteString, "https://ski.example.com:8443")
        XCTAssertEqual(Invite.server(from: "http://localhost:8787")?.absoluteString, "http://localhost:8787")
        XCTAssertNil(Invite.server(from: "http://ski.example.com"))
        XCTAssertNil(Invite.server(from: "ski"))
    }

    func testFriendPositionFollowsTheDay() throws {
        XCTAssertNil(FriendPosition(name: "Anna", live: LiveState(started: morning)))
        let run = try XCTUnwrap(FriendPosition(name: "Anna", live: Demo.engine(on: morning, until: 726).live))
        XCTAssertEqual(run.phase, .run)
        XCTAssertEqual(run.piste?.name, "Nordhang")
        XCTAssertNil(run.lift)
        let lift = try XCTUnwrap(FriendPosition(name: "Anna", live: Demo.engine(on: morning, until: 794).live))
        XCTAssertEqual(lift.lift, "Nordbahn")
        XCTAssertNil(lift.piste)
        XCTAssertEqual(lift.age(at: lift.time.addingTimeInterval(60)), .fresh)
        XCTAssertEqual(lift.age(at: lift.time.addingTimeInterval(600)), .old)
        XCTAssertEqual(lift.age(at: lift.time.addingTimeInterval(8000)), .gone)
        XCTAssertEqual(try JSONDecoder().decode(FriendPosition.self, from: JSONEncoder().encode(lift)), lift)
    }

    func testShortDistances() {
        XCTAssertEqual(Units(metric: true).distanceText(618), "620 m")
        XCTAssertEqual(Units(metric: false).distanceText(100), "330 ft")
    }

    // MARK: Extras

    func testSeasonStartsInSeptember() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func day(_ y: Int, _ m: Int, _ d: Int) -> SkiDay {
            let date = calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 9))!
            return SkiDay(start: date, end: date, resort: nil, runs: [], lifts: [], profile: [])
        }
        let all = [day(2026, 3, 1), day(2026, 12, 6), day(2027, 1, 4)]
        let season = Season(containing: all[2].start, from: all, calendar: calendar)
        XCTAssertEqual(season.title, "2026/27")
        XCTAssertEqual(season.days.map(\.id), [all[2].id, all[1].id])
        XCTAssertEqual(SkiCare.skiDays(since: all[1].start, in: all, calendar: calendar), 1)
    }

    func testLastLiftWarning() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        var last = LastLift()
        last.hour = 15
        last.minute = 45
        let parts = calendar.dateComponents([.hour, .minute], from: last.warning(on: morning, calendar: calendar))
        XCTAssertEqual(parts.hour, 15)
        XCTAssertEqual(parts.minute, 15)
    }

    func testGPX() {
        let text = GPX.file(name: "Kar & Co", points: Array(Demo.points(on: morning).prefix(3)))
        XCTAssertTrue(text.contains("<name>Kar &amp; Co</name>"))
        XCTAssertEqual(text.components(separatedBy: "<trkpt").count, 4)
    }

    func testInstallPermit() {
        let list = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>CreationDate</key><date>2026-12-22T18:00:00Z</date>
        <key>ExpirationDate</key><date>2026-12-29T18:00:00Z</date></dict></plist>
        """
        let file = Data([0x30, 0x82, 0xFF, 0x00]) + Data(list.utf8) + Data([0xA0, 0x82, 0x3C])
        XCTAssertEqual(InstallPermit.expiry(in: file), ISO8601DateFormatter().date(from: "2026-12-29T18:00:00Z"))
        XCTAssertNil(InstallPermit.expiry(in: Data([0x30, 0x82])))
        XCTAssertNil(InstallPermit.expiry(of: Bundle(for: Self.self)))
    }

    func testUnits() {
        XCTAssertEqual(Units(metric: true).speed(20), 72)
        XCTAssertEqual(Units(metric: false).speed(20), 45)
        XCTAssertEqual(Units(metric: false).height(100), 328)
    }
}
