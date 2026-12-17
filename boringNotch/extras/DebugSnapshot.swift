//
//  DebugSnapshot.swift
//  boringNotch (personal fork)
//
//  Development aid: GET http://127.0.0.1:<claudePort>/snapshot?view=home returns a
//  PNG of the notch window (the app draws its own view, so no screen-recording
//  permission is involved). Off unless `debugSnapshotEnabled` is set.
//

import AppKit
import Defaults

extension Defaults.Keys {
    static let debugSnapshotEnabled = Key<Bool>("debugSnapshotEnabled", default: false)
}

@MainActor
enum DebugSnapshot {
    static weak var viewModel: BoringViewModel?

    static func capture(query: String) async -> Data? {
        guard Defaults[.debugSnapshotEnabled] else { return nil }
        let params = Dictionary(uniqueKeysWithValues: query.split(separator: "&").compactMap { pair -> (String, String)? in
            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
            return kv.count == 2 ? (kv[0], kv[1]) : nil
        })
        let views: [String: NotchViews] = ["home": .home, "shelf": .shelf, "inbox": .inbox, "clipboard": .clipboard,
                                           "timer": .timer, "notes": .notes, "claude": .claude]
        let wantsOpen = params["view"] != nil && params["view"] != "closed"
        let restore = params["demo"] == "1" ? applyDemoData() : nil
        defer { restore?() }
        if let name = params["view"], let v = views[name] { BoringViewCoordinator.shared.currentView = v }
        if wantsOpen { viewModel?.open() } else if params["view"] == "closed" { viewModel?.close() }
        try? await Task.sleep(for: .seconds(Double(params["wait"] ?? "1.2") ?? 1.2))

        defer { if wantsOpen { viewModel?.close() } }
        guard let window = NSApp.windows.first(where: { ($0 is BoringNotchSkyLightWindow || $0 is BoringNotchWindow) && $0.isVisible }),
              let content = window.contentView else { return nil }
        content.layoutSubtreeIfNeeded()
        content.display()
        let rect = content.bounds
        guard let rep = content.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        content.cacheDisplay(in: rect, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    /// Sample content for README screenshots, so no real notifications, sessions,
    /// clipboard entries, notes or location end up in a picture. Returns a restore closure.
    private static func applyDemoData() -> () -> Void {
        let now = Date()
        let inbox = NotchInbox.shared
        inbox.demoMode = true
        let oldInbox = inbox.swapForDemo(items: [
            InboxItem(sourceID: "claude.personal", sourceName: "Claude", symbol: "sparkle", tint: .orange,
                      title: "web-app · İzin istiyor", body: "Bash: npm run build", date: now.addingTimeInterval(-40)),
            InboxItem(sourceID: "claude.personal", sourceName: "Claude", symbol: "sparkle", tint: .orange,
                      title: "api · Bitti", body: "42 testin hepsi geçiyor, değişiklikler kaydedildi.", date: now.addingTimeInterval(-600)),
            InboxItem(sourceID: "app.net.whatsapp.WhatsApp", sourceName: "WhatsApp", bundleID: "net.whatsapp.WhatsApp",
                      title: "Deniz", body: "Akşam yemeği hâlâ geçerli mi?", date: now.addingTimeInterval(-180)),
            InboxItem(sourceID: "timer", sourceName: "Zamanlayıcı", symbol: "timer", tint: .yellow,
                      title: "Süre doldu", body: "25 dk", date: now.addingTimeInterval(-1500)),
        ], badges: [
            AppBadge(bundleID: "com.apple.mail", title: "Mail", label: "4"),
            AppBadge(bundleID: "ru.keepcoder.Telegram", title: "Telegram", label: "2"),
        ])

        let claude = ClaudeSessionsManager.shared
        let oldSessions = claude.swapSessionsForDemo([
            ClaudeSession(id: "demo-1", cwd: "/Users/demo/web-app", isWork: false, hostBundleID: nil,
                          state: .waitingPermission(tool: "Bash", detail: "npm run build"), updated: now.addingTimeInterval(-40), started: now.addingTimeInterval(-900)),
            ClaudeSession(id: "demo-2", cwd: "/Users/demo/api", isWork: false, hostBundleID: nil,
                          state: .working, updated: now, started: now.addingTimeInterval(-300)),
            ClaudeSession(id: "demo-3", cwd: "/Users/demo/mobile-app", isWork: true, hostBundleID: nil,
                          state: .done(summary: "42 testin hepsi geçiyor, değişiklikler kaydedildi."), updated: now.addingTimeInterval(-600), started: now.addingTimeInterval(-3600)),
        ])

        let clip = ClipboardHistoryManager.shared
        let oldClips = clip.swapItemsForDemo([
            ClipboardItem(kind: .text("https://github.com/tekangun/boring.notch"), date: now.addingTimeInterval(-20), sourceBundleID: nil),
            ClipboardItem(kind: .text("brew install --cask boring-notch"), date: now.addingTimeInterval(-300), sourceBundleID: nil),
            ClipboardItem(kind: .text("Toplantı 15:00'e alındı, 2 numaralı oda"), date: now.addingTimeInterval(-1800), sourceBundleID: nil),
        ])

        let oldNote = Defaults[.quickNoteText]
        Defaults[.quickNoteText] = "• Süt al\n• Deniz'e cevap yaz\n• v2.7.3-plus.1 sürüm notları"
        let oldCity = WeatherManager.shared.swapCityForDemo("İstanbul")

        return {
            inbox.restoreFromDemo(oldInbox)
            inbox.demoMode = false
            _ = claude.swapSessionsForDemo(oldSessions)
            _ = clip.swapItemsForDemo(oldClips)
            Defaults[.quickNoteText] = oldNote
            _ = WeatherManager.shared.swapCityForDemo(oldCity)
        }
    }
}
