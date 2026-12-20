//
//  ExtrasSettingsView.swift
//  boringNotch (personal fork)
//

import Defaults
import SwiftUI

struct ExtrasSettings: View {
    @Default(.showSongTitleInClosedNotch) var showSongTitle
    @Default(.closedNotchTitleWidth) var titleWidth
    @Default(.closedTitlePlacement) var placement
    @Default(.closedNotchCenterExtra) var centerExtra
    @Default(.idlePlayer) var idlePlayer

    @Default(.autoHideWhenIdle) var autoHideWhenIdle
    @Default(.hideCompletelyInFullscreen) var hideCompletelyInFullscreen
    @Default(.fullscreenBannerDuration) var fullscreenBannerDuration
    @Default(.autoHideDelay) var autoHideDelay
    @Default(.autoHideStyle) var autoHideStyle
    @Default(.autoHideFadeOpacity) var autoHideFadeOpacity

    @Default(.openNotchWidthMode) var widthMode
    @Default(.openNotchWidth) var customWidth
    @Default(.openNotchWidthWithCamera) var widthWithCamera
    @Default(.openNotchWidthNoCamera) var widthNoCamera

    @Default(.weatherEnabled) var weatherEnabled
    @Default(.weatherLocationMode) var weatherLocationMode
    @Default(.weatherManualPlace) var weatherManualPlace
    @State private var citySearch = ""
    @State private var cityResults: [WeatherPlace] = []
    @State private var searchingCity = false
    @State private var searchTask: Task<Void, Never>?
    @Default(.weatherUnit) var weatherUnit
    @ObservedObject var weather = WeatherManager.shared

    @Default(.clipboardEnabled) var clipboardEnabled
    @Default(.clipboardLimit) var clipboardLimit
    @Default(.timerEnabled) var timerEnabled

    @Default(.inboxEnabled) var inboxEnabled
    @Default(.inboxExpiryMinutes) var inboxExpiryMinutes
    @Default(.appBadgesEnabled) var appBadgesEnabled
    @Default(.systemNotificationCapture) var systemNotificationCapture
    @Default(.badgeApps) var badgeApps
    @ObservedObject var inbox = NotchInbox.shared
    @State private var axTrusted: Bool?

    @Default(.claudeEnabled) var claudeEnabled
    @Default(.claudePort) var claudePort
    @Default(.claudeBannerSeconds) var claudeBannerSeconds
    @ObservedObject var claude = ClaudeSessionsManager.shared

    private var mainScreenHasCamera: Bool { (NSScreen.main?.safeAreaInsets.top ?? 0) > 0 }

    private func slider(_ title: LocalizedStringKey, _ value: Binding<CGFloat>, _ range: ClosedRange<CGFloat>, step: CGFloat = 10, unit: String = "pt") -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range, step: step)
            Text(verbatim: "\(Int(value.wrappedValue)) \(unit)").foregroundStyle(.secondary).frame(width: 52)
        }
    }

    private let knownApps: [(String, String)] = [
        ("net.whatsapp.WhatsApp", "WhatsApp"),
        ("ru.keepcoder.Telegram", "Telegram"),
        ("org.telegram.desktop", "Telegram Desktop"),
        ("com.apple.mail", "Mail"),
        ("com.apple.MobileSMS", "Messages"),
        ("com.tinyspeck.slackmacgap", "Slack"),
        ("com.hnc.Discord", "Discord"),
        ("com.microsoft.teams2", "Microsoft Teams"),
    ]

    private func appBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { badgeApps.contains(id) },
            set: { on in
                if on { if !badgeApps.contains(id) { badgeApps.append(id) } }
                else { badgeApps.removeAll { $0 == id } }
            })
    }

    private func runCitySearch(immediately: Bool) {
        searchTask?.cancel()
        let query = citySearch
        searchTask = Task {
            if !immediately { try? await Task.sleep(for: .milliseconds(450)) }
            guard !Task.isCancelled else { return }
            searchingCity = true
            let results = await WeatherManager.shared.search(query)
            guard !Task.isCancelled else { return }
            cityResults = results
            searchingCity = false
        }
    }

    var body: some View {
        Form {
            // Auto hide
            Section {
                Defaults.Toggle(key: .autoHideWhenIdle) { Text("Auto-hide when idle") }
                Picker("Style", selection: $autoHideStyle) {
                    ForEach(AutoHideStyle.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!autoHideWhenIdle)
                HStack {
                    Text("Faded opacity")
                    Slider(value: $autoHideFadeOpacity, in: 0.1...0.8, step: 0.05)
                    Text(verbatim: "\(Int(autoHideFadeOpacity * 100))%").foregroundStyle(.secondary).frame(width: 52)
                }
                .disabled(!autoHideWhenIdle || autoHideStyle == .hide)
                HStack {
                    Text("Delay")
                    Slider(value: $autoHideDelay, in: 1...15, step: 1)
                    Text("\(Int(autoHideDelay)) sec").foregroundStyle(.secondary).frame(width: 52)
                }
                .disabled(!autoHideWhenIdle)
                Defaults.Toggle(key: .autoHideOnlyWithoutCamera) { Text("Only on displays without a camera notch") }
                    .disabled(!autoHideWhenIdle)
            } header: {
                Text("Auto-hide")
            } footer: {
                Text("When music, timer, or banners are not active the notch fades or disappears, even if unread notifications remain (it wakes briefly when new ones arrive). Move the pointer to the top center of the screen to bring it back.")
            }

            // Full screen video
            Section {
                Defaults.Toggle(key: .hideCompletelyInFullscreen) { Text("Hide completely in full screen video") }
                HStack {
                    Text("Notification duration")
                    Slider(value: $fullscreenBannerDuration, in: 1...6, step: 0.5)
                    Text(verbatim: String(format: "%.1f s", fullscreenBannerDuration)).foregroundStyle(.secondary).frame(width: 52)
                }
                .disabled(!hideCompletelyInFullscreen)
            } header: {
                Text("Full screen")
            } footer: {
                Text("While a video plays in full screen the notch disappears entirely and does not open on hover. Notifications still appear briefly, then it hides again. Uses the \"Full screen behavior\" option under Media.")
            }

            // Open notch size
            Section {
                Picker("Width", selection: $widthMode) {
                    ForEach(OpenNotchWidthMode.allCases) { Text($0.label).tag($0) }
                }
                if widthMode == .automatic {
                    slider("Display with camera notch", $widthWithCamera, 440...maxOpenNotchWidth)
                    slider("Display without notch", $widthNoCamera, 440...maxOpenNotchWidth)
                } else {
                    slider("Open notch", $customWidth, 440...maxOpenNotchWidth)
                }
            } header: {
                Text("Open notch size")
            } footer: {
                Text(mainScreenHasCamera
                     ? "This display has a camera notch (MacBook). The width stays the same on every tab; changes apply the next time the notch opens."
                     : "This display has no notch (external monitor). The width stays the same on every tab; changes apply the next time the notch opens.")
            }

            // Music
            Section {
                Defaults.Toggle(key: .showSongTitleInClosedNotch) { Text("Show song title in the closed notch") }
                Picker("Placement", selection: $placement) {
                    ForEach(ClosedTitlePlacement.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!showSongTitle)
                Defaults.Toggle(key: .showArtistInClosedNotch) { Text("Also show the artist") }
                    .disabled(!showSongTitle)
                slider("Side area width", $titleWidth, 60...220)
                    .disabled(!showSongTitle || placement == .center)
                slider("Widen the middle area", $centerExtra, 0...240)
                    .disabled(!showSongTitle || placement == .sides)
                Picker("Play button when idle opens", selection: $idlePlayer) {
                    ForEach(IdlePlayer.allCases) { Text($0.label).tag($0) }
                }
            } header: {
                Text("Music")
            } footer: {
                Text("Automatic: on a display with a camera notch (MacBook) the title goes beside the notch; on a display without one (Mac mini + monitor) it is shown in the middle and scrolls if it doesn't fit. The idle play button setting applies to the Smart media source.")
            }

            // Notifications
            Section {
                Defaults.Toggle(key: .inboxEnabled) { Text("Collect notifications in the notch") }
                Defaults.Toggle(key: .appBadgesEnabled) { Text("Show unread counts from the Dock") }
                    .disabled(!inboxEnabled)
                Defaults.Toggle(key: .inboxMarkReadOnActivate) { Text("Mark as read when I switch to the app") }
                    .disabled(!inboxEnabled)
                Picker("Auto-clear after", selection: $inboxExpiryMinutes) {
                    Text("15 min").tag(15)
                    Text("30 min").tag(30)
                    Text("1 hour").tag(60)
                    Text("2 hours").tag(120)
                    Text("6 hours").tag(360)
                }
                .disabled(!inboxEnabled)
                Defaults.Toggle(key: .systemNotificationCapture) { Text("Capture notification banners (title and text)") }
                    .disabled(!inboxEnabled)
                Defaults.Toggle(key: .badgeAllApps) { Text("Count every app with a Dock badge") }
                    .disabled(!inboxEnabled || !appBadgesEnabled)
                Defaults.Toggle(key: .captureAllApps) { Text("Capture banners from every app") }
                    .disabled(!inboxEnabled || !systemNotificationCapture)
                ForEach(knownApps, id: \.0) { app in
                    Toggle(isOn: appBinding(app.0)) {
                        HStack(spacing: 6) {
                            SourceIcon(bundleID: app.0, symbol: "app", size: 16)
                            Text(verbatim: app.1)
                        }
                    }
                    .disabled(!inboxEnabled)
                }
                HStack(spacing: 6) {
                    Circle().fill(axTrusted == true ? .green : .orange).frame(width: 8, height: 8)
                    Text(axTrusted == true
                         ? "Accessibility permission granted"
                         : "Needs Accessibility permission (System Settings > Privacy & Security > Accessibility)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if axTrusted != true {
                        Button("Request") { XPCHelperClient.shared.requestAccessibilityAuthorization() }
                    }
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Notifications pile up in the notch with the unread count on the right and are grouped by source in the Notifications tab. Unread counts come from Dock badges; banner text is read from Notification Center when a banner appears.")
            }
            .task {
                axTrusted = await XPCHelperClient.shared.isAccessibilityAuthorized()
            }

            // Weather
            Section {
                Defaults.Toggle(key: .weatherEnabled) { Text("Show weather") }
                Picker("Location", selection: $weatherLocationMode) {
                    ForEach(WeatherLocationMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!weatherEnabled)
                if weatherLocationMode == .manual {
                    HStack {
                        Text("City")
                        Spacer()
                        Text(weatherManualPlace?.title ?? String(localized: "Not chosen"))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        TextField("Search for a city", text: $citySearch)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { runCitySearch(immediately: true) }
                            .onChange(of: citySearch) { _, _ in runCitySearch(immediately: false) }
                        if searchingCity { ProgressView().controlSize(.small) }
                    }
                    ForEach(cityResults) { place in
                        Button {
                            weatherManualPlace = place
                            cityResults = []
                            citySearch = ""
                        } label: {
                            HStack {
                                Image(systemName: place == weatherManualPlace ? "checkmark.circle.fill" : "mappin.circle")
                                    .foregroundStyle(place == weatherManualPlace ? Color.accentColor : .secondary)
                                Text(verbatim: place.title)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Picker("Unit", selection: $weatherUnit) {
                    ForEach(TemperatureUnit.allCases) { Text(verbatim: $0.rawValue).tag($0) }
                }
                .disabled(!weatherEnabled)
                Defaults.Toggle(key: .weatherInHeader) { Text("Temperature in the top bar") }
                    .disabled(!weatherEnabled)
                Defaults.Toggle(key: .weatherInHome) { Text("Weather card on the Home tab") }
                    .disabled(!weatherEnabled)
                HStack {
                    if let err = weather.errorText {
                        Text(err).foregroundStyle(.red)
                    } else if let t = weather.temperature {
                        Text(verbatim: "\(weather.cityName): \(Int(t.rounded()))° \(weather.conditionText)")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Refresh") { Task { await weather.refresh() } }
                }
            } header: {
                Text("Weather")
            } footer: {
                Text("Data: Open-Meteo (no key needed), refreshed every 30 minutes. Location is used only to look up the weather. Macs find their location through nearby Wi-Fi networks, so Wi-Fi must be on (it doesn't need to be connected). When the location can't be found, the last known location is used. You can also choose a city manually.")
            }

            // Tools
            Section {
                Defaults.Toggle(key: .clipboardEnabled) { Text("Clipboard history tab") }
                Stepper(value: $clipboardLimit, in: 5...200, step: 5) {
                    HStack {
                        Text("Items to keep")
                        Spacer()
                        Text(verbatim: "\(clipboardLimit)").foregroundStyle(.secondary)
                    }
                }
                .disabled(!clipboardEnabled)
                Defaults.Toggle(key: .timerEnabled) { Text("Timer tab (countdown + stopwatch)") }
                Defaults.Toggle(key: .timerShowInClosedNotch) { Text("Show running timer in the closed notch") }
                    .disabled(!timerEnabled)
                Defaults.Toggle(key: .notesEnabled) { Text("Quick note tab") }
            } header: {
                Text("Tools")
            } footer: {
                Text("Clipboard history is kept in memory only, never written to disk. Copies marked concealed by password managers are skipped.")
            }

            // Claude, Antigravity & ChatGPT
            Section {
                Defaults.Toggle(key: .claudeEnabled) { Text("AI agent notifications (Claude, Antigravity, ChatGPT)") }
                Defaults.Toggle(key: .claudeNotifyPermission) { Text("Notify on permission requests") }
                    .disabled(!claudeEnabled)
                Defaults.Toggle(key: .claudeAnswerPermissions) { Text("Answer Claude Code permission requests from the notch") }
                    .disabled(!claudeEnabled)
                Defaults.Toggle(key: .claudeNotifyDone) { Text("Notify when tasks finish") }
                    .disabled(!claudeEnabled)
                Defaults.Toggle(key: .claudeNotifyIdle) { Text("Notify when a session waits for input") }
                    .disabled(!claudeEnabled)
                Defaults.Toggle(key: .claudeSound) { Text("Play a sound") }
                    .disabled(!claudeEnabled)
                HStack {
                    Text("Banner duration")
                    Slider(value: $claudeBannerSeconds, in: 3...20, step: 1)
                    Text("\(Int(claudeBannerSeconds)) sec").foregroundStyle(.secondary).frame(width: 52)
                }
                .disabled(!claudeEnabled)
                HStack {
                    Text("Port")
                    Spacer()
                    TextField("", value: $claudePort, format: .number.grouping(.never))
                        .frame(width: 80)
                        .multilineTextAlignment(.trailing)
                }
                .disabled(!claudeEnabled)
                HStack {
                    Text("Hook token")
                    Spacer()
                    Button("Regenerate") { ClaudeSessionsManager.regenerateHookToken() }
                }
                .help(String(localized: "Hooks must send this secret. They read it from the app's settings on every event, so regenerating takes effect right away."))
                .disabled(!claudeEnabled)
                HStack(spacing: 6) {
                    Circle().fill(claude.listening ? .green : .red).frame(width: 8, height: 8)
                    if claude.listening {
                        Text("Listening on 127.0.0.1:\(String(claudePort)) · \(claude.sessions.count) sessions")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(claude.listenerError ?? String(localized: "Off")).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Claude, Antigravity & ChatGPT")
            } footer: {
                Text("Uses notch-claude-hook for Claude Code (~/.claude, ~/.claude-is) and ChatGPT/Codex (~/.codex/hooks.json), and notch-antigravity-hook for Gemini Antigravity (~/.gemini/config/hooks.json). Each session is tracked separately. Permission and question prompts stay visible longer until resolved. If you change the port, also change BORING_NOTCH_PORT for the hooks.")
            }
        }
        .navigationTitle("Extras")
    }
}
