//
//  ExtrasDefaults.swift
//  boringNotch (personal fork)
//
//  Settings keys for the features added by this fork.
//

import Defaults
import AppKit
import Foundation

enum TemperatureUnit: String, CaseIterable, Identifiable, Defaults.Serializable {
    case celsius = "°C"
    case fahrenheit = "°F"
    var id: String { rawValue }
}

/// How the open notch width is chosen.
enum OpenNotchWidthMode: String, CaseIterable, Identifiable, Defaults.Serializable {
    case automatic
    case custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: return String(localized: "Automatic (per display)")
        case .custom: return String(localized: "Manual")
        }
    }
}

/// What happens to the closed notch when idle.
enum AutoHideStyle: String, CaseIterable, Identifiable, Defaults.Serializable {
    case fade
    case hide
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fade: return String(localized: "Fade")
        case .hide: return String(localized: "Hide completely")
        }
    }
}

/// Which app the play button starts when nothing is playing.
enum IdlePlayer: String, CaseIterable, Identifiable, Defaults.Serializable {
    case automatic
    case spotify
    case appleMusic
    case system
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: return String(localized: "Automatic (Spotify if installed)")
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .system: return String(localized: "System default (last player)")
        }
    }

    static var spotifyInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil
    }

    /// The concrete choice after resolving `.automatic`.
    var resolved: IdlePlayer {
        guard self == .automatic else { return self }
        return Self.spotifyInstalled ? .spotify : .appleMusic
    }
}

/// Where the weather location comes from.
enum WeatherLocationMode: String, CaseIterable, Identifiable, Defaults.Serializable {
    case automatic
    case manual
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: return String(localized: "My location")
        case .manual: return String(localized: "Choose a city")
        }
    }
}

/// A place chosen manually for the weather.
struct WeatherPlace: Codable, Hashable, Identifiable, Defaults.Serializable {
    var name: String
    var region: String
    var country: String
    var latitude: Double
    var longitude: Double
    var id: String { "\(latitude),\(longitude)" }
    var title: String {
        var parts = [name]
        if !region.isEmpty && region != name { parts.append(region) }
        if !country.isEmpty { parts.append(country) }
        return parts.joined(separator: ", ")
    }
}

/// Where the song title goes in the closed notch.
enum ClosedTitlePlacement: String, CaseIterable, Identifiable, Defaults.Serializable {
    case automatic
    case sides
    case center
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: return String(localized: "Automatic")
        case .sides: return String(localized: "Beside the notch (wider)")
        case .center: return String(localized: "In the middle (scrolling)")
        }
    }
}

extension Defaults.Keys {
    // MARK: Song title in the closed notch
    static let showSongTitleInClosedNotch = Key<Bool>("showSongTitleInClosedNotch", default: true)
    static let showArtistInClosedNotch = Key<Bool>("showArtistInClosedNotch", default: true)
    static let closedNotchTitleWidth = Key<CGFloat>("closedNotchTitleWidth", default: 120)
    static let closedTitlePlacement = Key<ClosedTitlePlacement>("closedTitlePlacement2", default: .automatic)
    static let closedNotchCenterExtra = Key<CGFloat>("closedNotchCenterExtra", default: 60)

    static let idlePlayer = Key<IdlePlayer>("idlePlayer", default: .automatic)

    // MARK: Auto hide
    static let autoHideWhenIdle = Key<Bool>("autoHideWhenIdle", default: true)
    static let autoHideDelay = Key<Double>("autoHideDelay", default: 3)
    static let autoHideStyle = Key<AutoHideStyle>("autoHideStyle", default: .fade)
    static let autoHideFadeOpacity = Key<Double>("autoHideFadeOpacity", default: 0.35)
    static let autoHideOnlyWithoutCamera = Key<Bool>("autoHideOnlyWithoutCamera", default: false)
    /// Tam ekran videoda çentik tamamen kaybolur; yalnız bildirim şeritleri kısa süre görünür.
    static let hideCompletelyInFullscreen = Key<Bool>("hideCompletelyInFullscreen", default: true)
    static let fullscreenBannerDuration = Key<Double>("fullscreenBannerDuration", default: 3)

    // MARK: Open notch width
    static let openNotchWidthMode = Key<OpenNotchWidthMode>("openNotchWidthMode2", default: .automatic)
    static let openNotchWidth = Key<CGFloat>("openNotchWidth", default: 540)
    static let openNotchWidthWithCamera = Key<CGFloat>("openNotchWidthWithCamera", default: 620)
    static let openNotchWidthNoCamera = Key<CGFloat>("openNotchWidthNoCamera", default: 580)

    // MARK: Weather
    static let weatherEnabled = Key<Bool>("weatherEnabled", default: true)
    static let weatherLocationMode = Key<WeatherLocationMode>("weatherLocationMode", default: .automatic)
    static let weatherManualPlace = Key<WeatherPlace?>("weatherManualPlace", default: nil)
    /// Last location CoreLocation found ("lat,lon,name,timestamp"), used when it can't locate now
    /// (e.g. a Mac mini on Ethernet with Wi-Fi off).
    static let weatherLastLocation = Key<String>("weatherLastLocation", default: "")
    static let weatherUnit = Key<TemperatureUnit>("weatherUnit", default: .celsius)
    static let weatherInHeader = Key<Bool>("weatherInHeader", default: true)
    static let weatherInHome = Key<Bool>("weatherInHome", default: true)

    // MARK: Clipboard history
    static let clipboardEnabled = Key<Bool>("clipboardEnabled", default: true)
    static let clipboardLimit = Key<Int>("clipboardLimit", default: 30)

    // MARK: Timer
    static let timerEnabled = Key<Bool>("timerEnabled", default: true)
    static let timerShowInClosedNotch = Key<Bool>("timerShowInClosedNotch", default: true)
    static let timerLastDuration = Key<Double>("timerLastDuration", default: 300)

    // MARK: Quick note
    static let notesEnabled = Key<Bool>("notesEnabled", default: true)
    static let quickNoteText = Key<String>("quickNoteText", default: "")

    // MARK: Claude
    static let claudeEnabled = Key<Bool>("claudeEnabled", default: true)
    static let claudePort = Key<Int>("claudePort", default: 48765)
    /// Shared secret the hook scripts must send in X-Notch-Token. Generated by the app
    /// on first start; hooks read it with `defaults read theboringteam.boringnotch claudeHookToken`.
    static let claudeHookToken = Key<String>("claudeHookToken", default: "")
    static let claudeNotifyPermission = Key<Bool>("claudeNotifyPermission", default: true)
    static let claudeAnswerPermissions = Key<Bool>("claudeAnswerPermissions", default: true)
    static let claudeNotifyDone = Key<Bool>("claudeNotifyDone", default: true)
    static let claudeNotifyIdle = Key<Bool>("claudeNotifyIdle", default: false)
    static let claudeBannerSeconds = Key<Double>("claudeBannerSeconds", default: 6)
    static let claudeSound = Key<Bool>("claudeSound", default: true)

    // MARK: Notifications inbox
    static let inboxEnabled = Key<Bool>("inboxEnabled", default: true)
    /// Switching to an app marks what came from it as read.
    static let inboxMarkReadOnActivate = Key<Bool>("inboxMarkReadOnActivate", default: true)
    /// Minutes after which notifications are automatically cleared.
    static let inboxExpiryMinutes = Key<Int>("inboxExpiryMinutes", default: 30)
    static let appBadgesEnabled = Key<Bool>("appBadgesEnabled", default: true)
    static let badgeApps = Key<[String]>("badgeApps", default: [
        "net.whatsapp.WhatsApp",
        "ru.keepcoder.Telegram",
        "org.telegram.desktop",
        "com.apple.mail",
        "com.apple.MobileSMS",
    ])
    static let badgeAllApps = Key<Bool>("badgeAllApps", default: false)
    static let badgeBanner = Key<Bool>("badgeBanner", default: true)
    static let systemNotificationCapture = Key<Bool>("systemNotificationCapture", default: true)
    static let captureAllApps = Key<Bool>("captureAllApps", default: false)
}
