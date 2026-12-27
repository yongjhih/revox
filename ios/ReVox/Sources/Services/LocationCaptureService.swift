import CoreLocation
import Foundation

/// Captures privacy-friendly recording coordinates and human-readable venue/city labels
/// via CoreLocation so recordings can be browsed on a map just like a photo library.
@MainActor
public final class LocationCaptureService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published public var isGeotaggingEnabled: Bool = true
    @Published public private(set) var authorizationStatus: CLAuthorizationStatus
    @Published public private(set) var latestLocation: RecordingLocation?
    @Published public private(set) var statusLabel: String = "Location ready"

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var pendingContinuation: CheckedContinuation<CLLocation?, Never>?

    public override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    public func requestPermissionIfNeeded() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    public func captureCurrentLocation() async -> RecordingLocation? {
        guard isGeotaggingEnabled else { return nil }
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
            statusLabel = "Awaiting location permission"
            return latestLocation
        }
        if status == .denied || status == .restricted {
            statusLabel = "Location permission denied"
            return nil
        }

        let location: CLLocation?
        if let cached = manager.location, abs(cached.timestamp.timeIntervalSinceNow) < 120 {
            location = cached
        } else {
            location = await requestSingleFix(timeoutSeconds: 4.0)
        }

        guard let fix = location else {
            return latestLocation
        }

        let resolved = await reverseGeocode(fix)
        latestLocation = resolved
        statusLabel = resolved.shortDisplayName
        return resolved
    }

    private func requestSingleFix(timeoutSeconds: Double) async -> CLLocation? {
        // Prevent leaked continuation if two capture requests overlap
        if let existing = pendingContinuation {
            pendingContinuation = nil
            existing.resume(returning: manager.location)
        }
        return await withCheckedContinuation { continuation in
            pendingContinuation = continuation
            manager.requestLocation()

            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard let self, let cont = self.pendingContinuation else { return }
                self.pendingContinuation = nil
                cont.resume(returning: self.manager.location)
            }
        }
    }

    private func reverseGeocode(_ location: CLLocation) async -> RecordingLocation {
        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location)
            if let pm = placemarks.first {
                let placeName = pm.name
                    ?? pm.areasOfInterest?.first
                    ?? pm.thoroughfare
                    ?? pm.subLocality
                    ?? "Pinned Location"
                let locality = pm.locality ?? pm.subAdministrativeArea ?? pm.administrativeArea ?? ""
                return RecordingLocation(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    placeName: placeName,
                    locality: locality,
                    administrativeArea: pm.administrativeArea,
                    country: pm.country,
                    capturedAt: Date()
                )
            }
        } catch {
            // Fall back cleanly to coordinates when offline
        }

        return RecordingLocation(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            placeName: String(format: "%.4f, %.4f", location.coordinate.latitude, location.coordinate.longitude),
            locality: "Offline Coordinates",
            capturedAt: Date()
        )
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self?.statusLabel = "Location ready"
            } else if status == .denied || status == .restricted {
                self?.statusLabel = "Location disabled"
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last
        Task { @MainActor [weak self] in
            guard let self, let cont = self.pendingContinuation else { return }
            self.pendingContinuation = nil
            cont.resume(returning: latest)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, let cont = self.pendingContinuation else { return }
            self.pendingContinuation = nil
            cont.resume(returning: nil)
        }
    }
}
