//
//  PermissionsBootstrap.swift
//  boringNotch (personal fork)
//
//  Asks for the permissions the fork's features need right after launch,
//  instead of when a feature first happens to need them.
//

import Defaults
import Foundation

@MainActor
enum PermissionsBootstrap {
    static func run() {
        // Location for the weather
        if Defaults[.weatherEnabled] && Defaults[.weatherLocationMode] == .automatic {
            LocationProvider.shared.requestPermissionIfNeeded()
        }
        // Accessibility for Dock badges and notification banners (asked once per install)
        if Defaults[.inboxEnabled] && !Defaults[.askedAccessibilityForInbox] {
            Task {
                let trusted = await XPCHelperClient.shared.isAccessibilityAuthorized()
                if !trusted {
                    XPCHelperClient.shared.requestAccessibilityAuthorization()
                }
                Defaults[.askedAccessibilityForInbox] = true
            }
        }
    }
}

extension Defaults.Keys {
    static let askedAccessibilityForInbox = Key<Bool>("askedAccessibilityForInbox", default: false)
}
