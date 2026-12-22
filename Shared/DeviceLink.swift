import Foundation
import SkiCore
import WatchConnectivity

/// Connects phone and watch. Whichever one you start on records, and the other one shows it live.
final class DeviceLink: NSObject, WCSessionDelegate {
    var onLive: ((LiveState?) -> Void)?
    var onDay: ((DayPackage) -> Void)?
    var onArea: ((SkiArea) -> Void)?
    var onLastLift: ((LastLift) -> Void)?
    var onEnd: (() -> Void)?
    var onChange: (() -> Void)?

    private var lastSent = Date.distantPast
    private var lastPhase: RunDetector.Phase?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private var session: WCSession? {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return nil }
        return WCSession.default
    }

    var paired: Bool {
        #if os(iOS)
        return session.map { $0.isPaired && $0.isWatchAppInstalled } ?? false
        #else
        return session?.isCompanionAppInstalled ?? false
        #endif
    }

    /// Sends live numbers at most every two seconds, plus right away when a run or lift begins.
    func send(_ live: LiveState) {
        guard let session, session.isReachable else { return }
        guard live.phase != lastPhase || Date().timeIntervalSince(lastSent) >= 2 else { return }
        lastPhase = live.phase
        lastSent = Date()
        guard let data = try? JSONEncoder().encode(live) else { return }
        session.sendMessage(["live": data], replyHandler: nil, errorHandler: nil)
    }

    func sendStopped() {
        lastPhase = nil
        guard let session else { return }
        if session.isReachable { session.sendMessage(["stopped": true], replyHandler: nil, errorHandler: nil) }
    }

    /// Asks the device that is recording to end the day.
    func askToEnd() {
        session?.sendMessage(["end": true], replyHandler: nil, errorHandler: nil)
    }

    func send(_ lastLift: LastLift) {
        guard let data = try? JSONEncoder().encode(lastLift) else { return }
        try? session?.updateApplicationContext(["lastLift": data])
    }

    func send(areaFile: URL) {
        guard paired else { return }
        session?.transferFile(areaFile, metadata: ["kind": "area"])
    }

    /// Arrives even if the phone is off right now.
    func send(_ package: DayPackage) {
        guard let session, let data = try? JSONEncoder().encode(package) else { return }
        let url = URL.temporaryDirectory.appending(path: "\(package.day.id).package.json")
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        session.transferFile(url, metadata: ["kind": "day"])
    }

    // MARK: Receiving

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        DispatchQueue.main.async { [self] in
            if let data = message["live"] as? Data, let live = try? JSONDecoder().decode(LiveState.self, from: data) { onLive?(live) }
            if message["stopped"] != nil { onLive?(nil) }
            if message["end"] != nil { onEnd?() }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context["lastLift"] as? Data, let lift = try? JSONDecoder().decode(LastLift.self, from: data) else { return }
        DispatchQueue.main.async { self.onLastLift?(lift) }
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The file disappears when this method returns, so it is read here and not later.
        guard let data = try? Data(contentsOf: file.fileURL) else { return }
        if file.metadata?["kind"] as? String == "area", let area = try? JSONDecoder().decode(SkiArea.self, from: data) {
            DispatchQueue.main.async { self.onArea?(area) }
        } else if let package = try? JSONDecoder().decode(DayPackage.self, from: data) {
            DispatchQueue.main.async { self.onDay?(package) }
        }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard error == nil, fileTransfer.file.metadata?["kind"] as? String == "day" else { return }
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { self.onChange?() }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.onChange?() }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.onChange?() }
    }
    #endif
}
