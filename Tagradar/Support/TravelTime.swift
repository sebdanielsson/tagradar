import CoreLocation
import Foundation
import MapKit

/// The drive to a station from where the user is, from Apple Maps, as a `TimeToSpare`. Shared by
/// the app and the widget extension. The location only goes to Apple Maps, as it does in Maps.
@MainActor
enum TravelTime {
    /// The time to spare before a train leaving `departure` from `station`, driving from `origin`;
    /// nil when it is not worth asking or Maps cannot say.
    static func timeToSpare(
        from origin: CLLocation, to station: CLLocation, signature: String?, departure: Date, now: Date = .now
    ) async -> TimeToSpare? {
        guard TimeToSpare.isWorthEstimating(departure: departure, now: now),
              TimeToSpare.isWorthDriving(distance: origin.distance(from: station)) else { return nil }
        let request = MKDirections.Request()
        request.source = MKMapItem(location: origin, address: nil)
        request.destination = MKMapItem(location: station, address: nil)
        request.transportType = .automobile
        // Bounded: the widget waits for this before it can return its timeline at all.
        let directions = MKDirections(request: request)
        let timeout = Task {
            try? await Task.sleep(for: .seconds(8))
            directions.cancel()
        }
        defer { timeout.cancel() }
        guard let eta = try? await directions.calculateETA() else { return nil }
        return TimeToSpare(drive: eta.expectedTravelTime, departure: departure, estimatedAt: now, station: signature)
    }
}

/// One location fix for the widget extension, which has no `LocationManager`: the last known one
/// when it is recent, otherwise a fresh request that gives up after a few seconds.
@MainActor
final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// Nil when the user has not let widgets use their location.
    func fetch(timeout: Duration = .seconds(5)) async -> CLLocation? {
        guard manager.isAuthorizedForWidgetUpdates else { return nil }
        if let recent = manager.location, recent.timestamp.timeIntervalSinceNow > -10 * 60 {
            return recent
        }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.requestLocation()
            Task {
                try? await Task.sleep(for: timeout)
                self.finish(nil)
            }
        }
    }

    private func finish(_ location: CLLocation?) {
        continuation?.resume(returning: location)
        continuation = nil
    }

    nonisolated func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last
        Task { @MainActor in self.finish(latest) }
    }

    nonisolated func locationManager(_: CLLocationManager, didFailWithError _: any Error) {
        Task { @MainActor in self.finish(nil) }
    }
}
