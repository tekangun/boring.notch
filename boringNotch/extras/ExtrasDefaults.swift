//
//  ExtrasDefaults.swift
//  boringNotch (kişisel çatal)
//
//  Çatala eklenen özelliklerin ayar anahtarları.
//

import Defaults
import Foundation

enum TemperatureUnit: String, CaseIterable, Identifiable, Defaults.Serializable {
    case celsius = "°C"
    case fahrenheit = "°F"
    var id: String { rawValue }
}

/// Açık çentik genişliği nasıl belirlenir.
enum OpenNotchWidthMode: String, CaseIterable, Identifiable, Defaults.Serializable {
    case automatic = "Otomatik (ekrana göre)"
    case custom = "Elle"
    var id: String { rawValue }
}

/// Kapalı çentikte şarkı adının yeri.
enum ClosedTitlePlacement: String, CaseIterable, Identifiable, Defaults.Serializable {
    case automatic = "Otomatik"
    case sides = "Yanlarda (genişlet)"
    case center = "Ortada (kaydır)"
    var id: String { rawValue }
}

extension Defaults.Keys {
    // MARK: Kapalı çentikte şarkı adı
    static let showSongTitleInClosedNotch = Key<Bool>("showSongTitleInClosedNotch", default: true)
    static let showArtistInClosedNotch = Key<Bool>("showArtistInClosedNotch", default: true)
    static let closedNotchTitleWidth = Key<CGFloat>("closedNotchTitleWidth", default: 120)
    static let closedTitlePlacement = Key<ClosedTitlePlacement>("closedTitlePlacement", default: .automatic)
    static let closedNotchCenterExtra = Key<CGFloat>("closedNotchCenterExtra", default: 60)

    // MARK: Açık çentik genişliği
    static let openNotchWidthMode = Key<OpenNotchWidthMode>("openNotchWidthMode", default: .automatic)
    static let openNotchWidth = Key<CGFloat>("openNotchWidth", default: 540)
    static let openNotchWidthWithCamera = Key<CGFloat>("openNotchWidthWithCamera", default: 620)
    static let openNotchWidthNoCamera = Key<CGFloat>("openNotchWidthNoCamera", default: 520)

    // MARK: Hava durumu
    static let weatherEnabled = Key<Bool>("weatherEnabled", default: true)
    static let weatherCity = Key<String>("weatherCity", default: "İstanbul")
    static let weatherUnit = Key<TemperatureUnit>("weatherUnit", default: .celsius)
    static let weatherInHeader = Key<Bool>("weatherInHeader", default: true)
    static let weatherInHome = Key<Bool>("weatherInHome", default: true)

    // MARK: Pano geçmişi
    static let clipboardEnabled = Key<Bool>("clipboardEnabled", default: true)
    static let clipboardLimit = Key<Int>("clipboardLimit", default: 30)

    // MARK: Zamanlayıcı
    static let timerEnabled = Key<Bool>("timerEnabled", default: true)
    static let timerShowInClosedNotch = Key<Bool>("timerShowInClosedNotch", default: true)
    static let timerLastDuration = Key<Double>("timerLastDuration", default: 300)

    // MARK: Hızlı not
    static let notesEnabled = Key<Bool>("notesEnabled", default: true)
    static let quickNoteText = Key<String>("quickNoteText", default: "")

    // MARK: Claude
    static let claudeEnabled = Key<Bool>("claudeEnabled", default: true)
    static let claudePort = Key<Int>("claudePort", default: 48765)
    static let claudeNotifyPermission = Key<Bool>("claudeNotifyPermission", default: true)
    static let claudeNotifyDone = Key<Bool>("claudeNotifyDone", default: true)
    static let claudeNotifyIdle = Key<Bool>("claudeNotifyIdle", default: false)
    static let claudeBannerSeconds = Key<Double>("claudeBannerSeconds", default: 6)
    static let claudeSound = Key<Bool>("claudeSound", default: true)
}
