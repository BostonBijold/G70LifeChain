import CoreLocation

/// One-shot GPS fix for each scan. Returns nil rather than blocking a scan when location is
/// denied or slow: the server accepts `gps: null`.
@MainActor
final class LocationProvider {
    private let manager = CLLocationManager()

    var isDenied: Bool {
        let s = manager.authorizationStatus
        return s == .denied || s == .restricted
    }

    func requestPermission() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    func currentPoint(timeout: Duration = .seconds(4)) async -> GPSPoint? {
        if isDenied { return nil }
        // A fix from the last 30 seconds is good enough and instant.
        if let last = manager.location, last.timestamp.timeIntervalSinceNow > -30, last.horizontalAccuracy >= 0 {
            return Self.point(last)
        }
        return await withTaskGroup(of: GPSPoint?.self) { group in
            group.addTask {
                do {
                    var best: GPSPoint?
                    for try await update in CLLocationUpdate.liveUpdates() {
                        guard let loc = update.location, loc.horizontalAccuracy >= 0 else { continue }
                        best = Self.point(loc)
                        if loc.horizontalAccuracy <= 50 { return best }
                    }
                    return best
                } catch {
                    return nil
                }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// City and country for a GPS fix, via the system reverse geocoder. Nil if offline, slow or unresolved:
    /// the scan still goes through with coordinates only.
    func place(for gps: GPSPoint?, timeout: Duration = .seconds(3)) async -> Place? {
        guard let gps else { return nil }
        let location = CLLocation(latitude: gps.lat, longitude: gps.lng)
        return await withTaskGroup(of: Place?.self) { group in
            group.addTask {
                guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
                return Place(city: mark.locality ?? mark.subAdministrativeArea ?? mark.administrativeArea,
                             country: mark.country, lat: gps.lat, lng: gps.lng)
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    nonisolated private static func point(_ loc: CLLocation) -> GPSPoint {
        GPSPoint(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude, accuracyM: loc.horizontalAccuracy)
    }
}
