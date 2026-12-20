//
//  ExtrasViews.swift
//  boringNotch (personal fork)
//
//  Extra tabs of the open notch (notifications, clipboard, timer, note, Claude),
//  weather pieces and closed-notch views. Text literals are localized through
//  Localizable.xcstrings (English source, Turkish translation).
//

import Defaults
import SwiftUI

// MARK: - Shared

private struct ExtrasPanel<Content: View, Trailing: View>: View {
    let title: String
    let icon: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(.gray)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.gray)
                Spacer()
                trailing
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, 4)
    }
}

private struct PillButton: View {
    let title: LocalizedStringKey
    var icon: String? = nil
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon) }
                Text(title).lineLimit(1).fixedSize()
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(prominent ? Color.white.opacity(0.9) : Color.white.opacity(0.12)))
            .foregroundStyle(prominent ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
    }
}

private struct EmptyPlaceholder: View {
    let icon: String
    let text: String
    var tint: Color = .gray

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title2).foregroundStyle(tint)
            Text(text).font(.caption).multilineTextAlignment(.center)
        }
        .foregroundStyle(.gray)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

func relativeShort(_ date: Date) -> String {
    let s = Int(Date().timeIntervalSince(date))
    if s < 60 { return String(localized: "now") }
    if s < 3600 { return String(localized: "\(s / 60)m") }
    if s < 86400 { return String(localized: "\(s / 3600)h") }
    return String(localized: "\(s / 86400)d")
}

/// App icon or SF Symbol for a notification source.
struct SourceIcon: View {
    let bundleID: String?
    let symbol: String?
    var tint: Color = .white
    var size: CGFloat = 18

    var body: some View {
        if let bundleID {
            AppIcon(for: bundleID)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: symbol ?? "bell.fill")
                .font(.system(size: size * 0.7, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
        }
    }
}

// MARK: - Weather

struct WeatherHeaderChip: View {
    @ObservedObject var weather = WeatherManager.shared

    var body: some View {
        if weather.temperature != nil {
            HStack(spacing: 3) {
                Image(systemName: weather.symbolName)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 12))
                Text(weather.formatted(weather.temperature))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 6)
            .help("\(weather.cityName): \(weather.conditionText)")
        }
    }
}

struct WeatherHomeCard: View {
    @ObservedObject var weather = WeatherManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let err = weather.errorText, weather.temperature == nil {
                Image(systemName: "cloud.slash").font(.title2).foregroundStyle(.gray)
                Text(err).font(.caption).foregroundStyle(.gray)
            } else {
                Text(weather.cityName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.gray)
                    .lineLimit(1)
                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: weather.symbolName)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 24))
                    Text(weather.formatted(weather.temperature))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
                Text(weather.conditionText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Text(verbatim: "↑\(weather.formatted(weather.high))  ↓\(weather.formatted(weather.low))")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.gray)
                HStack(spacing: 5) {
                    ForEach(weather.hourly.prefix(4)) { h in
                        VStack(spacing: 2) {
                            Text(h.time, format: .dateTime.hour(.twoDigits(amPM: .omitted)))
                                .font(.system(size: 9))
                                .foregroundStyle(.gray)
                            Image(systemName: WeatherManager.symbol(for: h.code, isDay: h.isDay))
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 10))
                            Text(weather.formatted(h.temperature))
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, 8)
        .onTapGesture { Task { await weather.refresh() } }
    }
}

// MARK: - Notifications inbox

struct InboxView: View {
    @ObservedObject var inbox = NotchInbox.shared
    @State private var expanded: String?

    var body: some View {
        ExtrasPanel(title: String(localized: "Notifications"), icon: "bell.fill") {
            if !inbox.items.isEmpty {
                Button("Clear all") { inbox.clearAll() }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.gray)
            }
        } content: {
            if inbox.items.isEmpty && inbox.badges.isEmpty {
                EmptyPlaceholder(icon: "bell.slash", text: String(localized: "No notifications"))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        if !inbox.badges.isEmpty { badgeStrip }
                        ForEach(inbox.groups) { group in
                            groupView(group)
                        }
                    }
                }
            }
        }
        .onAppear { inbox.setViewing(true); inbox.markAllRead() }
        .onDisappear { inbox.setViewing(false); inbox.purgeRead() }
    }

    /// Unread counts from the Dock (WhatsApp, Telegram, Mail…)
    private var badgeStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(inbox.badges) { b in
                    Button {
                        if let id = b.bundleID { NotchInbox.openApp(id) }
                    } label: {
                        HStack(spacing: 5) {
                            SourceIcon(bundleID: b.bundleID, symbol: "app.badge", size: 16)
                            Text(b.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                            Text(b.label)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(Color.red))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Open \(b.title)"))
                }
            }
        }
    }

    @ViewBuilder
    private func groupView(_ group: InboxGroup) -> some View {
        let isExpanded = expanded == group.sourceID
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                SourceIcon(bundleID: group.bundleID, symbol: group.symbol, tint: group.tint, size: 16)
                Text(group.sourceName).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(verbatim: "\(group.items.count)")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.white.opacity(0.15)))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    withAnimation(.smooth) { expanded = isExpanded ? nil : group.sourceID }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down").foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
                Button {
                    inbox.clear(sourceID: group.sourceID)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Clear"))
            }
            ForEach(group.items.prefix(isExpanded ? 30 : 2)) { item in
                InboxRow(item: item)
            }
            if !isExpanded && group.items.count > 2 {
                Button(String(localized: "+\(group.items.count - 2) more")) {
                    withAnimation(.smooth) { expanded = group.sourceID }
                }
                .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.gray).padding(.leading, 22)
            }
        }
    }
}

private struct InboxRow: View {
    let item: InboxItem
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(item.read ? Color.clear : item.tint == .white ? Color.blue : item.tint)
                .frame(width: 5, height: 5).padding(.top, 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                if !item.body.isEmpty {
                    Text(item.body).font(.system(size: 11)).foregroundStyle(.gray).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Text(relativeShort(item.date)).font(.system(size: 10)).foregroundStyle(.gray)
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(hovering ? 0.1 : 0.04)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { NotchInbox.shared.open(item) }
    }
}

// MARK: - Clipboard history

struct ClipboardHistoryView: View {
    @ObservedObject var manager = ClipboardHistoryManager.shared

    var body: some View {
        ExtrasPanel(title: String(localized: "Clipboard history"), icon: "list.clipboard") {
            if !manager.items.isEmpty {
                Button("Clear") { manager.clear() }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.gray)
            }
        } content: {
            if manager.items.isEmpty {
                EmptyPlaceholder(icon: "doc.on.clipboard", text: String(localized: "Things you copy will appear here"))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 3) {
                        ForEach(manager.items) { item in
                            ClipboardRow(item: item, copied: manager.justCopiedID == item.id)
                        }
                    }
                }
            }
        }
    }
}

private struct ClipboardRow: View {
    let item: ClipboardItem
    let copied: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            if case .image(let img) = item.kind {
                Image(nsImage: img).resizable().scaledToFill()
                    .frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: item.icon).frame(width: 22).foregroundStyle(.gray)
            }
            Text(item.preview)
                .font(.system(size: 12))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if copied {
                Label("Copied", systemImage: "checkmark").font(.system(size: 10)).foregroundStyle(.green)
            } else if hovering {
                Button {
                    ClipboardHistoryManager.shared.remove(item)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
            } else {
                Text(relativeShort(item.date)).font(.system(size: 10)).foregroundStyle(.gray)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hovering ? 0.12 : 0.05)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { ClipboardHistoryManager.shared.copy(item) }
    }
}

// MARK: - Timer

struct TimerTabView: View {
    @ObservedObject var timer = TimerManager.shared

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("", selection: $timer.mode) {
                    ForEach(TimerManager.Mode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 190)

                if timer.mode == .countdown { countdownControls } else { stopwatchControls }
            }
            .frame(width: 200, alignment: .leading)

            Group {
                if timer.mode == .countdown { countdownDisplay } else { stopwatchDisplay }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, 6)
    }

    private var countdownDisplay: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: 6)
            Circle()
                .trim(from: 0, to: timer.countdownProgress)
                .stroke(Color.orange, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.1), value: timer.countdownProgress)
            VStack(spacing: 2) {
                Text(TimerManager.format(ceil(timer.countdownRemaining)))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                if timer.countdownRunning {
                    Text(Date().addingTimeInterval(timer.countdownRemaining), style: .time)
                        .font(.system(size: 10)).foregroundStyle(.gray)
                }
            }
        }
        .frame(width: 118, height: 118)
    }

    private var countdownControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                ForEach([1, 3, 5, 10, 25], id: \.self) { m in
                    Button(String(localized: "\(m) min")) {
                        timer.resetCountdown()
                        timer.setDuration(Double(m * 60))
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                }
            }
            HStack(spacing: 5) {
                PillButton(title: "-1 min") { timer.adjust(by: -60) }
                PillButton(title: "+1 min") { timer.adjust(by: 60) }
                PillButton(title: "+10 sec") { timer.adjust(by: 10) }
            }
            HStack(spacing: 6) {
                if timer.countdownRunning {
                    PillButton(title: "Pause", icon: "pause.fill", prominent: true) { timer.pauseCountdown() }
                } else {
                    PillButton(title: "Start", icon: "play.fill", prominent: true) { timer.startCountdown() }
                }
                PillButton(title: "Reset", icon: "arrow.counterclockwise") { timer.resetCountdown() }
            }
        }
    }

    private var stopwatchDisplay: some View {
        VStack(spacing: 6) {
            Text(TimerManager.format(timer.stopwatchElapsed, showFraction: true))
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            if !timer.laps.isEmpty {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(Array(timer.laps.enumerated()), id: \.offset) { idx, lap in
                            HStack {
                                Text("Lap \(timer.laps.count - idx)").foregroundStyle(.gray)
                                Spacer()
                                Text(TimerManager.format(lap, showFraction: true)).monospacedDigit()
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(.white)
                        }
                    }
                }
                .frame(width: 170, height: 60)
            }
        }
    }

    private var stopwatchControls: some View {
        HStack(spacing: 6) {
            if timer.stopwatchRunning {
                PillButton(title: "Stop", icon: "pause.fill", prominent: true) { timer.pauseStopwatch() }
                PillButton(title: "Lap", icon: "flag.fill") { timer.lap() }
            } else {
                PillButton(title: timer.stopwatchElapsed > 0 ? "Resume" : "Start", icon: "play.fill", prominent: true) {
                    timer.startStopwatch()
                }
                PillButton(title: "Reset", icon: "arrow.counterclockwise") { timer.resetStopwatch() }
            }
        }
    }
}

// MARK: - Quick note

struct QuickNoteView: View {
    @Default(.quickNoteText) var text

    var body: some View {
        ExtrasPanel(title: String(localized: "Quick note"), icon: "note.text") {
            HStack(spacing: 10) {
                Text("\(text.count) characters").font(.system(size: 10)).foregroundStyle(.gray)
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.plain).foregroundStyle(.gray).help(String(localized: "Copy note"))
                Button {
                    text = ""
                } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).foregroundStyle(.gray).help(String(localized: "Delete note"))
            }
        } content: {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(.white)
                    .padding(6)
                if text.isEmpty {
                    Text("Click to type…")
                        .font(.system(size: 13))
                        .foregroundStyle(.gray)
                        .padding(.leading, 11).padding(.top, 6)
                        .allowsHitTesting(false)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
        }
        .onAppear { NotchKeyboardFocus.shared.allowsKey = true }
        .onDisappear { NotchKeyboardFocus.shared.release() }
    }
}

// MARK: - Claude

struct ClaudeSessionsView: View {
    @ObservedObject var manager = ClaudeSessionsManager.shared

    var body: some View {
        ExtrasPanel(title: headerText, icon: "sparkle") {
            HStack(spacing: 10) {
                Circle().fill(manager.listening ? Color.green : Color.red).frame(width: 6, height: 6)
                    .help(manager.listening
                          ? String(localized: "Listening for hooks (127.0.0.1:\(String(Defaults[.claudePort])))")
                          : (manager.listenerError ?? String(localized: "Off")))
                if manager.sessions.contains(where: { if case .done = $0.state { return true } else { return false } }) {
                    Button("Clear finished") { manager.clearFinished() }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.gray)
                }
            }
        } content: {
            if manager.sessions.isEmpty {
                EmptyPlaceholder(
                    icon: "sparkle",
                    text: manager.listening
                        ? String(localized: "Claude Code, Antigravity and ChatGPT sessions will appear here.\nPermission requests and finished tasks are shown instantly.")
                        : (manager.listenerError ?? String(localized: "AI notifications are off")),
                    tint: .orange)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(manager.sortedSessions) { s in
                            ClaudeSessionRow(session: s)
                        }
                    }
                }
            }
        }
    }

    private var headerText: String {
        let base = (manager.attentionCount > 0 || manager.workingCount > 0)
            ? String(localized: "Agents")
            : String(localized: "Claude, Antigravity & ChatGPT")
        var parts = [base]
        if manager.attentionCount > 0 { parts.append(String(localized: "\(manager.attentionCount) waiting")) }
        if manager.workingCount > 0 { parts.append(String(localized: "\(manager.workingCount) working")) }
        return parts.joined(separator: " · ")
    }
}

private struct ClaudeSessionRow: View {
    let session: ClaudeSession
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            statusIcon.frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if session.agent == .antigravity {
                        SourceIcon(bundleID: "com.google.antigravity", symbol: "sparkles", tint: .blue, size: 13)
                    } else if session.agent == .chatgpt {
                        SourceIcon(bundleID: "com.openai.codex", symbol: "bubble.left.and.text.bubble.right.fill", tint: .teal, size: 13)
                    }
                    Text(session.project)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if session.agent == .antigravity {
                        Text(verbatim: "Antigravity")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(Color.indigo.opacity(0.6)))
                            .foregroundStyle(.white)
                    } else if session.agent == .chatgpt {
                        Text(verbatim: "ChatGPT")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(Color.teal.opacity(0.6)))
                            .foregroundStyle(.white)
                    }
                    if session.isWork {
                        Text("Work")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(Color.blue.opacity(0.5)))
                            .foregroundStyle(.white)
                    }
                    Text(statusText).font(.system(size: 11)).foregroundStyle(statusColor)
                }
                if !detailText.isEmpty {
                    Text(detailText)
                        .font(.system(size: 11))
                        .foregroundStyle(.gray)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 4)
            if ClaudeSessionsManager.shared.hasPendingDecision(session) {
                BannerActionButton(title: String(localized: "Deny"), tint: .red, compact: true) {
                    ClaudeSessionsManager.shared.decide(session, allow: false)
                }
                BannerActionButton(title: String(localized: "Allow"), tint: .green, compact: true) {
                    ClaudeSessionsManager.shared.decide(session, allow: true)
                }
            } else if hovering {
                if session.hostBundleID != nil {
                    Button {
                        ClaudeSessionsManager.shared.focus(session)
                    } label: {
                        Image(systemName: "arrow.up.forward.app").foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Go to the session's window"))
                }
                Button {
                    ClaudeSessionsManager.shared.remove(session)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
            } else {
                Text(relativeShort(session.updated)).font(.system(size: 10)).foregroundStyle(.gray)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(session.needsAttention ? Color.orange.opacity(hovering ? 0.25 : 0.16) : Color.white.opacity(hovering ? 0.12 : 0.05))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { ClaudeSessionsManager.shared.focus(session) }
    }

    @ViewBuilder private var statusIcon: some View {
        switch session.state {
        case .working:
            ProgressView().controlSize(.small).scaleEffect(0.7)
        case .waitingPermission:
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
        case .waitingInput:
            Image(systemName: "ellipsis.bubble.fill").foregroundStyle(.yellow)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        }
    }

    private var statusText: String {
        switch session.state {
        case .working: return String(localized: "working")
        case .waitingPermission: return String(localized: "needs permission")
        case .waitingInput: return String(localized: "waiting for input")
        case .done: return String(localized: "done")
        }
    }

    private var statusColor: Color {
        switch session.state {
        case .working: return .gray
        case .waitingPermission: return .orange
        case .waitingInput: return .yellow
        case .done: return .green
        }
    }

    private var detailText: String {
        switch session.state {
        case .working: return ""
        case .waitingPermission(let tool, let detail): return detail.isEmpty ? tool : "\(tool): \(detail)"
        case .waitingInput(let m): return m
        case .done(let s): return s
        }
    }
}

// MARK: - Closed notch

struct ClosedNotchBannerView: View {
    let banner: NotchBanner
    let notchWidth: CGFloat
    let height: CGFloat

    private let sideWidth: CGFloat = 150

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    if let app = banner.appBundleID {
                        SourceIcon(bundleID: app, symbol: nil, size: 16)
                    } else {
                        Image(systemName: banner.icon)
                            .foregroundStyle(banner.tint)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(banner.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let badge = banner.badge {
                        Text(badge)
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(Color.blue.opacity(0.55)))
                            .foregroundStyle(.white)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 6)
                .frame(width: sideWidth)

                Rectangle().fill(.black).frame(width: notchWidth)

                HStack {
                    Spacer(minLength: 0)
                    Text(banner.subtitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(banner.tint)
                        .lineLimit(1)
                }
                .padding(.trailing, 6)
                .frame(width: sideWidth)
            }
            .frame(height: height)

            if let detail = banner.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: notchWidth + sideWidth * 2 - 24)
                    .padding(.bottom, banner.buttons.isEmpty ? 8 : 4)
                    .padding(.top, 2)
            }

            if !banner.buttons.isEmpty {
                HStack(spacing: 8) {
                    ForEach(banner.buttons) { b in
                        BannerActionButton(title: b.title, tint: b.tint, action: b.action)
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }
}

/// Small pill button used for Allow / Deny on banners and session rows.
struct BannerActionButton: View {
    let title: String
    let tint: Color
    var compact = false
    let action: @MainActor () -> Void
    @State private var hovering = false

    var body: some View {
        Button { action() } label: {
            Text(title)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, compact ? 8 : 14)
                .padding(.vertical, compact ? 2 : 4)
                .background(Capsule().fill(tint.opacity(hovering ? 0.85 : 0.6)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Shows a running timer in the closed notch when nothing else is playing.
struct ClosedNotchTimerView: View {
    @ObservedObject var timer = TimerManager.shared
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: timer.countdownRunning ? "timer" : "stopwatch")
                .foregroundStyle(.orange)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 70, alignment: .center)
            Rectangle().fill(.black).frame(width: notchWidth)
            Text(timer.closedDisplayText)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.orange)
                .frame(width: 70, alignment: .center)
        }
        .frame(height: height)
    }
}

/// Unread count pill for the right side of the closed notch.
struct InboxCountPill: View {
    let count: Int

    var body: some View {
        Text(verbatim: count > 99 ? "99+" : "\(count)")
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .monospacedDigit()
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 16)
            .background(Capsule().fill(Color.red))
            .foregroundStyle(.white)
    }
}

/// Closed notch when only unread notifications exist: source icons left, count right.
struct ClosedNotchInboxView: View {
    @ObservedObject var inbox = NotchInbox.shared
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: -4) {
                ForEach(Array(inbox.unreadSources.prefix(3).enumerated()), id: \.offset) { _, src in
                    SourceIcon(bundleID: src.bundleID, symbol: src.symbol, tint: src.tint, size: 15)
                }
            }
            .frame(width: 56, alignment: .center)
            Rectangle().fill(.black).frame(width: notchWidth)
            InboxCountPill(count: inbox.totalUnread)
                .frame(width: 56, alignment: .center)
        }
        .frame(height: height)
    }
}
