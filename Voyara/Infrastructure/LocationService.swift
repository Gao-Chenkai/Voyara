import Combine
import CoreLocation
import Foundation

/// Bridges CLLocationManager's delegate callbacks into one async request at a
/// time. The app uses this only as an optional route origin, never as required
/// trip data.
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    private var continuation: CheckedContinuation<Coordinate?, Never>?

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    func requestCurrentLocation() async -> Coordinate? {
        // Keep the continuation alive across the authorization prompt and the
        // eventual location callback; denied access resolves with nil.
        switch manager.authorizationStatus {
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        case .authorizedAlways, .authorizedWhenInUse:
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
                manager.requestLocation()
            }
        default:
            return nil
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Authorization can complete before the original request returns, so
        // start the location request from the delegate callback.
        authorizationStatus = manager.authorizationStatus
        if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestLocation()
        } else if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            continuation?.resume(returning: nil)
            continuation = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Use the most recent sample and clear the continuation before any
        // later callback can attempt to resume it a second time.
        continuation?.resume(returning: locations.last.map { Coordinate($0.coordinate) })
        continuation = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Routing remains available between saved places when location fails.
        continuation?.resume(returning: nil)
        continuation = nil
    }
}
