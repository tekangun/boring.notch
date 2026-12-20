//
//  NotchInbox.swift
//  boringNotch (personal fork)
//
//  Accumulates notifications (Claude, timer, captured system notifications
//  such as WhatsApp / Telegram / Mail) grouped by source, plus Dock badge
//  counts. The closed notch shows the unread total on the right side.
//

import AppKit
import Combine
import Defaults
import SwiftUI

struct InboxItem: Identifiable, Equatable {
    let id = UUID()
    var sourceID: String          // e.g. "claude.personal", "timer", "app.net.whatsapp.WhatsApp"
    var sourceName: String
    var bundleID: String? = nil   // app to open on click
    var symbol: String? = nil     // SF Symbol when no app icon
    var tint: Color = .white
    var title: String
    var body: String
    var date = Date()
    var read = false
    var resolveKey: String? = nil // removed automatically when resolved (e.g. permission granted)
    var claudeSessionID: String? = nil
    var claudeHostBundleID: String? = nil
    var claudeIsWork = false
    var agent: ClaudeSession.Agent = .claude

    static func == (l: InboxItem, r: InboxItem) -> Bool { l.id == r.id && l.read == r.read }
}

struct InboxGroup: Identifiable {
    var id: String { sourceID }
    let sourceID: String
    let sourceName: String
    let bundleID: String?
    let symbol: String?
    let tint: Color
    let items: [InboxItem]
    var unread: Int { items.filter { !$0.read }.count }
}

struct AppBadge: Identifiable, Equatable {
    var id: String { bundleID ?? title }
    let bundleID: String?
    let title: String
    let label: String
    var count: Int { Int(label.filter(\.isNumber)) ?? 1 }
}

@MainActor
final class NotchInbox: ObservableObject {
    static let shared = NotchInbox()

    @Published private(set) var items: [InboxItem] = []
    /// README screenshots: real data is swapped out while true (see DebugSnapshot).
    var demoMode = false
    @Published private(set) var badges: [AppBadge] = []
    /// Badge counts the user has already seen (opening the inbox updates this).
    @Published private(set) var seenBadgeCounts: [String: Int] = [:]

    private var badgeTimer: Timer?
    private var bannerTimer: Timer?
    private var pruneTimer: Timer?
    private var isViewingInbox = false
    private var seenBannerKeys: [String: Date] = [:]
    private var cancellables = Set<AnyCancellable>()

    private var activationWork: DispatchWorkItem?

    private init() {
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .compactMap { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier }
            .receive(on: RunLoop.main)
            .sink { [weak self] bundle in self?.appActivated(bundle) }
            .store(in: &cancellables)
        Defaults.publisher(.inboxEnabled)
            .sink { [weak self] change in
                guard let self else { return }
                if change.newValue { self.start() } else { self.stop() }
            }
            .store(in: &cancellables)
    }

    // MARK: Counts

    var unreadItems: Int { items.filter { !$0.read }.count }

    var unseenBadgeCount: Int {
        badges.reduce(0) { sum, b in sum + max(0, b.count - (seenBadgeCounts[b.id] ?? 0)) }
    }

    /// Total shown on the right side of the closed notch. An app that has both a Dock
    /// badge and captured banners is counted once (the larger of the two).
    var totalUnread: Int {
        var perApp: [String: Int] = [:]
        var other = 0
        for item in items where !item.read {
            if let b = item.bundleID, item.claudeSessionID == nil { perApp[b, default: 0] += 1 } else { other += 1 }
        }
        for b in badges {
            let unseen = max(0, b.count - (seenBadgeCounts[b.id] ?? 0))
            perApp[b.id] = max(perApp[b.id] ?? 0, unseen)
        }
        return other + perApp.values.reduce(0, +)
    }

    /// Small icons for the closed notch (sources with unread things, most recent first).
    var unreadSources: [(bundleID: String?, symbol: String?, tint: Color)] {
        var out: [(String?, String?, Color)] = []
        var seen = Set<String>()
        for item in items where !item.read && !seen.contains(item.sourceID) {
            seen.insert(item.sourceID)
            out.append((item.bundleID, item.symbol, item.tint))
        }
        for b in badges where b.count > (seenBadgeCounts[b.id] ?? 0) && !seen.contains("app.\(b.id)") {
            seen.insert("app.\(b.id)")
            out.append((b.bundleID, nil, .white))
        }
        return out.map { (bundleID: $0.0, symbol: $0.1, tint: $0.2) }
    }

    var groups: [InboxGroup] {
        let grouped = Dictionary(grouping: items, by: \.sourceID)
        return grouped.values.compactMap { list -> InboxGroup? in
            guard let first = list.first else { return nil }
            return InboxGroup(sourceID: first.sourceID, sourceName: first.sourceName,
                              bundleID: first.bundleID, symbol: first.symbol, tint: first.tint,
                              items: list.sorted { $0.date > $1.date })
        }
        .sorted { ($0.items.first?.date ?? .distantPast) > ($1.items.first?.date ?? .distantPast) }
    }

    // MARK: Items

    func add(_ item: InboxItem) {
        pruneExpired()
        if let key = item.resolveKey { items.removeAll { $0.resolveKey == key } }
        items.insert(item, at: 0)
        let limit = 150
        if items.count > limit { items.removeLast(items.count - limit) }
    }

    func setViewing(_ viewing: Bool) {
        isViewingInbox = viewing
    }

    func purgeRead() {
        guard !demoMode else { return }
        items.removeAll { $0.read && $0.resolveKey == nil }
    }

    func pruneExpired() {
        guard !demoMode else { return }
        let ttl = TimeInterval(max(1, Defaults[.inboxExpiryMinutes]) * 60)
        let now = Date()
        items.removeAll { item in
            if now.timeIntervalSince(item.date) > ttl { return true }
            if !isViewingInbox && item.read && item.resolveKey == nil { return true }
            return false
        }
    }

    func resolve(key: String) {
        items.removeAll { $0.resolveKey == key }
    }

    func markAllRead() {
        for i in items.indices { items[i].read = true }
        for b in badges { seenBadgeCounts[b.id] = b.count }
    }

    /// Removes everything that came from `bundleID` (the user is in that app now,
    /// or its Dock badge went away).
    func markRead(bundleID: String) {
        let before = items.count
        items.removeAll { $0.bundleID == bundleID && $0.claudeSessionID == nil }
        var changed = items.count != before
        if let b = badges.first(where: { $0.id == bundleID }), (seenBadgeCounts[b.id] ?? 0) != b.count {
            seenBadgeCounts[b.id] = b.count; changed = true
        }
        if changed { NotchBannerCenter.shared.dismissAll(appBundleID: bundleID) }
    }

    /// The user is working in a Claude / Antigravity session again: its finished / waiting items are handled.
    func markClaudeSessionHandled(_ sessionID: String) {
        items.removeAll { $0.claudeSessionID == sessionID }
    }

    /// A Claude, Antigravity, or ChatGPT host app (terminal, editor, desktop app) came to the front.
    func markClaudeRead(hostBundleID: String) {
        let claudeApps = Set(AppOpener.claudePersonalApps + AppOpener.claudeWorkApps)
        let antigravityApps = Set(AppOpener.antigravityApps)
        let chatgptApps = Set(AppOpener.chatgptApps)
        let sessions = ClaudeSessionsManager.shared.sessions
        items.removeAll { item in
            guard let sid = item.claudeSessionID else { return false }
            // waiting permission / question requests stay until they are answered
            if item.resolveKey != nil { return false }
            let session = sessions.first { $0.id == sid }
            let agent = session?.agent ?? item.agent
            let host = session?.hostBundleID ?? item.claudeHostBundleID
            if host == hostBundleID { return true }
            if host == nil {
                switch agent {
                case .antigravity: return antigravityApps.contains(hostBundleID)
                case .chatgpt: return chatgptApps.contains(hostBundleID)
                case .claude: return claudeApps.contains(hostBundleID)
                }
            }
            return false
        }
    }

    func clear(sourceID: String) {
        items.removeAll { $0.sourceID == sourceID }
    }

    func clearAll() {
        items.removeAll()
        markAllRead()
    }

    func remove(_ item: InboxItem) {
        items.removeAll { $0.id == item.id }
    }

    func open(_ item: InboxItem) {
        if let sid = item.claudeSessionID {
            let s = ClaudeSessionsManager.shared.sessions.first { $0.id == sid }
            ClaudeSessionsManager.openSession(agent: s?.agent ?? item.agent,
                                              hostBundleID: s?.hostBundleID ?? item.claudeHostBundleID,
                                              isWork: s?.isWork ?? item.claudeIsWork)
        } else if let bundle = item.bundleID {
            Self.openApp(bundle)
        }
        if item.resolveKey == nil {
            items.removeAll { $0.id == item.id }
        } else if let idx = items.firstIndex(where: { $0.id == item.id }) {
            items[idx].read = true
        }
    }

    static func openApp(_ bundleID: String) {
        AppOpener.open(bundleID: bundleID)
    }

    // MARK: Polling (Dock badges + Notification Center banners via the XPC helper)

    /// After an app has been in front for a moment, what came from it counts as read.
    private func appActivated(_ bundleID: String) {
        activationWork?.cancel()
        guard Defaults[.inboxMarkReadOnActivate], bundleID != Bundle.main.bundleIdentifier else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID else { return }
            self.markRead(bundleID: bundleID)
            self.markClaudeRead(hostBundleID: bundleID)
        }
        activationWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func start() {
        guard badgeTimer == nil else { return }
        badgeTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.pollBadges() }
        }
        bannerTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.pollBanners() }
        }
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pruneExpired() }
        }
        Task { await pollBadges() }
    }

    func stop() {
        badgeTimer?.invalidate(); badgeTimer = nil
        bannerTimer?.invalidate(); bannerTimer = nil
        pruneTimer?.invalidate(); pruneTimer = nil
        badges = []
    }

    private func pollBadges() async {
        if demoMode { return }
        guard Defaults[.appBadgesEnabled] else {
            if !badges.isEmpty { badges = [] }
            return
        }
        let json = await XPCHelperClient.shared.dockBadgesJSON()
        guard let data = json.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: String]]
        else { return }

        let tracked = Set(Defaults[.badgeApps])
        let all = Defaults[.badgeAllApps]
        let own = Bundle.main.bundleIdentifier
        let newBadges = list.compactMap { d -> AppBadge? in
            let bundle = d["bundle"]
            guard bundle != own else { return nil }
            if !all { guard let bundle, tracked.contains(bundle) else { return nil } }
            return AppBadge(bundleID: bundle, title: d["title"] ?? "", label: d["badge"] ?? "")
        }

        // Announce increases
        for b in newBadges {
            let old = badges.first { $0.id == b.id }?.count ?? 0
            if b.count > old && Defaults[.badgeBanner] && !Defaults[.systemNotificationCapture] {
                NotchBannerCenter.shared.show(NotchBanner(
                    key: "badge-\(b.id)", icon: "bell.badge.fill", tint: .red,
                    title: b.title, subtitle: String(localized: "\(b.count) unread"),
                    appBundleID: b.bundleID, duration: 4, openView: .inbox,
                    action: b.bundleID.map { id in { NotchInbox.openApp(id) } }))
            }
        }
        // Badge went down or away: read elsewhere (another device, or inside the app).
        // Keep at most that many captured banners unread for the app (newest first).
        for old in badges {
            let now = newBadges.first { $0.id == old.id }?.count ?? 0
            guard now < old.count else { continue }
            var budget = now
            var toRemove = Set<UUID>()
            for item in items where !item.read && item.bundleID == old.id && item.claudeSessionID == nil {
                if budget > 0 { budget -= 1 } else { toRemove.insert(item.id) }
            }
            if !toRemove.isEmpty { items.removeAll { toRemove.contains($0.id) } }
            if now == 0 { NotchBannerCenter.shared.dismissAll(appBundleID: old.id) }
        }
        // Badges that disappeared were read elsewhere: forget seen counts
        for id in seenBadgeCounts.keys where !newBadges.contains(where: { $0.id == id }) {
            seenBadgeCounts[id] = nil
        }
        for b in newBadges where (seenBadgeCounts[b.id] ?? 0) > b.count {
            seenBadgeCounts[b.id] = b.count
        }
        if newBadges != badges { badges = newBadges }
    }

    private func pollBanners() async {
        if demoMode { return }
        guard Defaults[.systemNotificationCapture] else { return }
        let json = await XPCHelperClient.shared.notificationBannersJSON()
        guard let data = json.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !list.isEmpty
        else { return }

        let now = Date()
        seenBannerKeys = seenBannerKeys.filter { now.timeIntervalSince($0.value) < 600 }

        for banner in list {
            let texts = (banner["texts"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let desc = banner["description"] as? String ?? ""
            let key = texts.joined(separator: "|") + "#" + desc
            guard seenBannerKeys[key] == nil else { continue }
            seenBannerKeys[key] = now

            guard let parsed = Self.parseBanner(texts: texts, description: desc) else { continue }
            if parsed.bundleID == Bundle.main.bundleIdentifier { continue }
            let tracked = Set(Defaults[.badgeApps])
            if !Defaults[.captureAllApps], let b = parsed.bundleID, !tracked.contains(b) { continue }
            if !Defaults[.captureAllApps] && parsed.bundleID == nil { continue }

            add(InboxItem(
                sourceID: "app.\(parsed.bundleID ?? parsed.appName)",
                sourceName: parsed.appName,
                bundleID: parsed.bundleID,
                symbol: parsed.bundleID == nil ? "app.badge" : nil,
                title: parsed.title,
                body: parsed.body
            ))
        }
    }

    /// Notification Center banners expose texts like [App, Title, Body] or a
    /// description "App, Title, Body". Match the app name against running apps.
    private static func parseBanner(texts: [String], description: String) -> (appName: String, bundleID: String?, title: String, body: String)? {
        var parts = texts
        if parts.isEmpty {
            parts = description.components(separatedBy: ", ").filter { !$0.isEmpty }
        }
        guard !parts.isEmpty else { return nil }

        let apps = NSWorkspace.shared.runningApplications
        func bundle(for name: String) -> String? {
            apps.first { $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame }?.bundleIdentifier
        }

        var appName = ""
        var bundleID: String?
        // The app name is usually the first text or the first component of the description.
        let descFirst = description.components(separatedBy: ", ").first ?? ""
        if let b = bundle(for: parts[0]) {
            appName = parts.removeFirst(); bundleID = b
        } else if !descFirst.isEmpty, let b = bundle(for: descFirst) {
            appName = descFirst; bundleID = b
            if parts.first == descFirst { parts.removeFirst() }
        } else {
            appName = descFirst.isEmpty ? String(localized: "Notification") : descFirst
        }
        // Drop relative time labels such as "now" / "şimdi"
        parts.removeAll { $0.count <= 12 && ($0.lowercased() == "now" || $0.lowercased() == "şimdi" || $0.hasSuffix(" ago") || $0.hasSuffix(" önce")) }
        let title = parts.first ?? appName
        let body = parts.dropFirst().joined(separator: " ")
        return (appName, bundleID, title, body)
    }
}

extension NotchInbox {
    /// Swaps the visible data (for screenshots) and returns the previous values.
    func swapForDemo(items newItems: [InboxItem], badges newBadges: [AppBadge]) -> ([InboxItem], [AppBadge], [String: Int]) {
        let old = (items, badges, seenBadgeCounts)
        items = newItems
        badges = newBadges
        seenBadgeCounts = [:]
        return old
    }

    func restoreFromDemo(_ old: ([InboxItem], [AppBadge], [String: Int])) {
        items = old.0
        badges = old.1
        seenBadgeCounts = old.2
    }
}
