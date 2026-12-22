import CoreLocation
import CoreMotion
import SkiCore

/// GPS plus barometer, delivered as finished points on the main thread.
final class SkiSensors: NSObject, CLLocationManagerDelegate {
    var onPoint: ((TrackPoint) -> Void)?
    var onPermission: ((CLAuthorizationStatus) -> Void)?
    var heartRate: Double?

    private let location = CLLocationManager()
    private let altimeter = CMAltimeter()
    private var fuser = AltitudeFuser()
    private var barometer: Double?
    private var once: ((CLLocation) -> Void)?
    private var running = false

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.activityType = .fitness
    }

    var permission: CLAuthorizationStatus { location.authorizationStatus }

    func start() {
        running = true
        fuser = AltitudeFuser()
        barometer = nil
        if permission == .notDetermined { location.requestWhenInUseAuthorization() }
        // On the watch this keeps recording even when there is no workout, for example without access to Health.
        location.allowsBackgroundLocationUpdates = true
        #if os(iOS)
        location.pausesLocationUpdatesAutomatically = false
        location.showsBackgroundLocationIndicator = true
        #endif
        location.startUpdatingLocation()
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                if let data { self?.barometer = data.relativeAltitude.doubleValue }
            }
        }
    }

    func stop() {
        running = false
        location.stopUpdatingLocation()
        altimeter.stopRelativeAltitudeUpdates()
        location.allowsBackgroundLocationUpdates = false
    }

    /// A single position, only if the user has already agreed.
    func whereAmI(_ done: @escaping (CLLocation) -> Void) {
        guard permission == .authorizedWhenInUse || permission == .authorizedAlways else { return }
        once = done
        location.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let last = locations.last, let done = once {
            once = nil
            done(last)
        }
        guard running else { return }
        for l in locations where l.horizontalAccuracy >= 0 {
            onPoint?(TrackPoint(
                time: l.timestamp,
                coordinate: Coordinate(l.coordinate.latitude, l.coordinate.longitude),
                altitude: fuser.altitude(gps: l.altitude, verticalAccuracy: l.verticalAccuracy, barometer: barometer),
                speed: max(0, l.speed),
                accuracy: l.horizontalAccuracy,
                heartRate: heartRate
            ))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        once = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onPermission?(manager.authorizationStatus)
    }
}
