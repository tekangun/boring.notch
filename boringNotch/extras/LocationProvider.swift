//
//  LocationProvider.swift
//  boringNotch (personal fork)
//
//  One-shot current location for the weather (CoreLocation), with the place
//  name from reverse geocoding. Falls back to nil when permission is denied.
//

import CoreLocation
import Foundation

@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    static let shared = LocationProvider()

    private let manager = CLLocationManager()
    private var waiters: [CheckedContinuation<CLLocation?, Never>] = []
    private(set) var lastLocation: CLLocation?
    private(set) var lastPlaceName: String?

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Diagnostics for /status.
    var debugInfo: [String: Any] {
        [
            "servicesEnabled": CLLocationManager.locationServicesEnabled(),
            "authorization": manager.authorizationStatus.rawValue,
            "hasLocation": lastLocation != nil,
            "lastError": lastError ?? "",
            "place": lastPlaceName ?? "",
        ]
    }
    private(set) var lastError: String?

    /// Ask for permission up front (first launch) so the prompt doesn't appear later.
    func requestPermissionIfNeeded() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestAlwaysAuthorization()
        }
    }

    var isDenied: Bool {
        let s = manager.authorizationStatus
        return s == .denied || s == .restricted
    }

    private var isAuthorized: Bool {
        let s = manager.authorizationStatus
        return s != .notDetermined && s != .denied && s != .restricted
    }

    /// Current location (cached for 20 minutes).
    func currentLocation() async -> CLLocation? {
        if let l = lastLocation, Date().timeIntervalSince(l.timestamp) < 20 * 60 { return l }
        guard CLLocationManager.locationServicesEnabled(), !isDenied else { return nil }
        return await withCheckedContinuation { cont in
            waiters.append(cont)
            if waiters.count == 1 {
                if manager.authorizationStatus == .notDetermined {
                    // "Always" so the weather can refresh in the background without asking again.
                    manager.requestAlwaysAuthorization()
                } else {
                    manager.requestLocation()
                }
                // Give up after 15 seconds
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(15))
                    self.finish(nil)
                }
            }
        }
    }

    func placeName(for location: CLLocation) async -> String? {
        if let name = lastPlaceName, let l = lastLocation, l.distance(from: location) < 2000 { return name }
        let marks = try? await CLGeocoder().reverseGeocodeLocation(location)
        let m = marks?.first
        let name = m?.locality ?? m?.subAdministrativeArea ?? m?.administrativeArea
        lastPlaceName = name
        return name
    }

    private func finish(_ location: CLLocation?) {
        if let location { lastLocation = location }
        let w = waiters
        waiters.removeAll()
        w.forEach { $0.resume(returning: location) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard !self.waiters.isEmpty else {
                // Permission granted later (e.g. in System Settings): refresh the weather now.
                if self.isAuthorized { await WeatherManager.shared.refresh() }
                return
            }
            if self.isAuthorized {
                manager.requestLocation()
            } else if self.isDenied {
                self.finish(nil)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let loc = locations.last
        Task { @MainActor in self.finish(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.lastError = error.localizedDescription
            self.finish(nil)
        }
    }
}
