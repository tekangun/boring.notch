//
//  ExtrasViews.swift
//  boringNotch (kişisel çatal)
//
//  Açık çentikteki ek sekmeler: pano, zamanlayıcı, not, Claude; ve hava durumu parçaları.
//

import Defaults
import SwiftUI

// MARK: - Ortak

private struct ExtrasPanel<Content: View>: View {
    let title: String
    let icon: String
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(.gray)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.gray)
                Spacer()
                if let trailing { trailing }
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, 4)
    }
}

private struct PillButton: View {
    let title: String
    var icon: String? = nil
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon) }
                Text(title)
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

private func relative(_ date: Date) -> String {
    let s = Int(Date().timeIntervalSince(date))
    if s < 60 { return "şimdi" }
    if s < 3600 { return "\(s / 60) dk" }
    if s < 86400 { return "\(s / 3600) sa" }
    return "\(s / 86400) g"
}

// MARK: - Hava durumu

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
                Text("↑\(weather.formatted(weather.high))  ↓\(weather.formatted(weather.low))")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.gray)
                HStack(spacing: 7) {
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

// MARK: - Pano geçmişi

struct ClipboardHistoryView: View {
    @ObservedObject var manager = ClipboardHistoryManager.shared

    var body: some View {
        ExtrasPanel(
            title: "Pano geçmişi",
            icon: "list.clipboard",
            trailing: manager.items.isEmpty ? nil : AnyView(
                Button("Temizle") { manager.clear() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.gray)
            )
        ) {
            if manager.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard").font(.title2)
                    Text("Kopyaladıkların burada görünecek").font(.caption)
                }
                .foregroundStyle(.gray)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                Label("Kopyalandı", systemImage: "checkmark").font(.system(size: 10)).foregroundStyle(.green)
            } else if hovering {
                Button {
                    ClipboardHistoryManager.shared.remove(item)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
            } else {
                Text(relative(item.date)).font(.system(size: 10)).foregroundStyle(.gray)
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

// MARK: - Zamanlayıcı

struct TimerTabView: View {
    @ObservedObject var timer = TimerManager.shared

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("", selection: $timer.mode) {
                    ForEach(TimerManager.Mode.allCases) { Text($0.rawValue).tag($0) }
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

    // Geri sayım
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
                    Button("\(m)dk") {
                        timer.resetCountdown()
                        timer.setDuration(Double(m * 60))
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                }
            }
            HStack(spacing: 5) {
                PillButton(title: "-1 dk") { timer.adjust(by: -60) }
                PillButton(title: "+1 dk") { timer.adjust(by: 60) }
                PillButton(title: "+10 sn") { timer.adjust(by: 10) }
            }
            HStack(spacing: 6) {
                if timer.countdownRunning {
                    PillButton(title: "Duraklat", icon: "pause.fill", prominent: true) { timer.pauseCountdown() }
                } else {
                    PillButton(title: "Başlat", icon: "play.fill", prominent: true) { timer.startCountdown() }
                }
                PillButton(title: "Sıfırla", icon: "arrow.counterclockwise") { timer.resetCountdown() }
            }
        }
    }

    // Kronometre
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
                                Text("Tur \(timer.laps.count - idx)").foregroundStyle(.gray)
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
                PillButton(title: "Durdur", icon: "pause.fill", prominent: true) { timer.pauseStopwatch() }
                PillButton(title: "Tur", icon: "flag.fill") { timer.lap() }
            } else {
                PillButton(title: timer.stopwatchElapsed > 0 ? "Devam" : "Başlat", icon: "play.fill", prominent: true) {
                    timer.startStopwatch()
                }
                PillButton(title: "Sıfırla", icon: "arrow.counterclockwise") { timer.resetStopwatch() }
            }
        }
    }
}

// MARK: - Hızlı not

struct QuickNoteView: View {
    @Default(.quickNoteText) var text

    var body: some View {
        ExtrasPanel(
            title: "Hızlı not",
            icon: "note.text",
            trailing: AnyView(
                HStack(spacing: 10) {
                    Text("\(text.count) karakter").font(.system(size: 10)).foregroundStyle(.gray)
                    Button {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(text, forType: .string)
                    } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.plain).foregroundStyle(.gray).help("Notu kopyala")
                    Button {
                        text = ""
                    } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).foregroundStyle(.gray).help("Notu sil")
                }
            )
        ) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(.white)
                    .padding(6)
                if text.isEmpty {
                    Text("Yazmak için tıkla…")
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
        ExtrasPanel(
            title: headerText,
            icon: "sparkle",
            trailing: AnyView(
                HStack(spacing: 10) {
                    Circle().fill(manager.listening ? Color.green : Color.red).frame(width: 6, height: 6)
                        .help(manager.listening ? "Hook'lar dinleniyor (127.0.0.1:\(Defaults[.claudePort]))" : (manager.listenerError ?? "Kapalı"))
                    if manager.sessions.contains(where: { if case .done = $0.state { return true } else { return false } }) {
                        Button("Bitenleri temizle") { manager.clearFinished() }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.gray)
                    }
                }
            )
        ) {
            if manager.sessions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "sparkle").font(.title2).foregroundStyle(.orange)
                    Text(manager.listening
                         ? "Claude Code oturumları burada görünecek.\nİzin istekleri ve biten işler anında bildirilir."
                         : (manager.listenerError ?? "Claude bildirimleri kapalı"))
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.gray)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        var parts = ["Claude"]
        if manager.attentionCount > 0 { parts.append("\(manager.attentionCount) bekliyor") }
        if manager.workingCount > 0 { parts.append("\(manager.workingCount) çalışıyor") }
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
                    Text(session.project)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if session.profile == "İş" {
                        Text("İş")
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
            if hovering {
                if session.hostBundleID != nil {
                    Button {
                        ClaudeSessionsManager.shared.focus(session)
                    } label: {
                        Image(systemName: "arrow.up.forward.app").foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .help("Oturumun penceresine git")
                }
                Button {
                    ClaudeSessionsManager.shared.remove(session)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
            } else {
                Text(relative(session.updated)).font(.system(size: 10)).foregroundStyle(.gray)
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
        case .working: return "çalışıyor"
        case .waitingPermission: return "izin istiyor"
        case .waitingInput: return "yanıt bekliyor"
        case .done: return "bitti"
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

// MARK: - Kapalı çentik şeridi

struct ClosedNotchBannerView: View {
    let banner: NotchBanner
    let notchWidth: CGFloat
    let height: CGFloat

    private let sideWidth: CGFloat = 150

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: banner.icon)
                        .foregroundStyle(banner.tint)
                        .font(.system(size: 13, weight: .semibold))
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
                    .padding(.bottom, 8)
                    .padding(.top, 2)
            }
        }
    }
}

/// Müzik çalmıyorken kapalı çentikte çalışan zamanlayıcıyı gösterir.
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
            Text(timer.countdownRunning
                 ? TimerManager.format(ceil(timer.countdownRemaining))
                 : TimerManager.format(timer.stopwatchElapsed))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.orange)
                .frame(width: 70, alignment: .center)
        }
        .frame(height: height)
    }
}
