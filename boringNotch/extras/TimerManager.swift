//
//  TimerManager.swift
//  boringNotch (kişisel çatal)
//
//  Geri sayım ve kronometre.
//

import AppKit
import Combine
import Defaults
import SwiftUI

@MainActor
final class TimerManager: ObservableObject {
    static let shared = TimerManager()

    enum Mode: String, CaseIterable, Identifiable {
        case countdown
        case stopwatch
        var id: String { rawValue }
        var label: String {
            self == .countdown ? String(localized: "Countdown") : String(localized: "Stopwatch")
        }
    }

    @Published var mode: Mode = .countdown

    // Geri sayım
    @Published var countdownDuration: TimeInterval = Defaults[.timerLastDuration]
    @Published private(set) var countdownRemaining: TimeInterval = Defaults[.timerLastDuration]
    @Published private(set) var countdownRunning = false
    @Published private(set) var countdownFinishedAt: Date?
    private var countdownEnd: Date?

    // Kronometre
    @Published private(set) var stopwatchElapsed: TimeInterval = 0
    @Published private(set) var stopwatchRunning = false
    @Published private(set) var laps: [TimeInterval] = []
    private var stopwatchStart: Date?
    private var stopwatchAccumulated: TimeInterval = 0

    private var ticker: Timer?

    private init() {}

    var countdownActive: Bool { countdownRunning || (countdownRemaining > 0 && countdownRemaining < countdownDuration) }
    var anythingRunning: Bool { countdownRunning || stopwatchRunning }

    /// Kapalı çentikte gösterilecek metin (geri sayım öncelikli).
    var closedDisplayText: String {
        countdownRunning ? Self.format(ceil(countdownRemaining)) : Self.format(stopwatchElapsed)
    }

    /// Yer yokken şarkı ile dönüşümlü göstermek için: 4 sn şarkı, 4 sn zamanlayıcı.
    var alternatePhase: Bool {
        Int(Date().timeIntervalSinceReferenceDate / 4) % 2 == 1
    }

    var countdownProgress: Double {
        guard countdownDuration > 0 else { return 0 }
        return 1 - countdownRemaining / countdownDuration
    }

    // MARK: Geri sayım

    func setDuration(_ seconds: TimeInterval) {
        let s = max(1, min(seconds, 24 * 3600))
        countdownDuration = s
        Defaults[.timerLastDuration] = s
        if !countdownRunning { countdownRemaining = s }
    }

    func adjust(by delta: TimeInterval) {
        if countdownRunning, let end = countdownEnd {
            let newEnd = end.addingTimeInterval(delta)
            guard newEnd > Date() else { return }
            countdownEnd = newEnd
            countdownDuration = max(countdownDuration + delta, 1)
            tick()
        } else {
            setDuration(countdownRemaining + delta)
        }
    }

    func startCountdown() {
        if countdownRemaining <= 0 { countdownRemaining = countdownDuration }
        countdownEnd = Date().addingTimeInterval(countdownRemaining)
        countdownRunning = true
        countdownFinishedAt = nil
        ensureTicker()
    }

    func pauseCountdown() {
        tick()
        countdownRunning = false
        countdownEnd = nil
        stopTickerIfIdle()
    }

    func resetCountdown() {
        countdownRunning = false
        countdownEnd = nil
        countdownRemaining = countdownDuration
        countdownFinishedAt = nil
        stopTickerIfIdle()
    }

    func dismissFinished() {
        countdownFinishedAt = nil
    }

    // MARK: Kronometre

    func startStopwatch() {
        stopwatchStart = Date()
        stopwatchRunning = true
        ensureTicker()
    }

    func pauseStopwatch() {
        if let start = stopwatchStart { stopwatchAccumulated += Date().timeIntervalSince(start) }
        stopwatchStart = nil
        stopwatchRunning = false
        stopwatchElapsed = stopwatchAccumulated
        stopTickerIfIdle()
    }

    func resetStopwatch() {
        stopwatchRunning = false
        stopwatchStart = nil
        stopwatchAccumulated = 0
        stopwatchElapsed = 0
        laps.removeAll()
        stopTickerIfIdle()
    }

    func lap() {
        guard stopwatchRunning else { return }
        laps.insert(stopwatchElapsed, at: 0)
    }

    // MARK: Zamanlama

    private func ensureTicker() {
        guard ticker == nil else { return }
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func stopTickerIfIdle() {
        if !anythingRunning {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private func tick() {
        if countdownRunning, let end = countdownEnd {
            let remaining = end.timeIntervalSinceNow
            if remaining <= 0 {
                countdownRemaining = 0
                countdownRunning = false
                countdownEnd = nil
                finishCountdown()
            } else {
                countdownRemaining = remaining
            }
        }
        if stopwatchRunning, let start = stopwatchStart {
            stopwatchElapsed = stopwatchAccumulated + Date().timeIntervalSince(start)
        }
        stopTickerIfIdle()
    }

    private func finishCountdown() {
        countdownFinishedAt = Date()
        NSSound(named: "Glass")?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { NSSound(named: "Glass")?.play() }
        NotchBannerCenter.shared.show(
            NotchBanner(
                icon: "timer",
                tint: .orange,
                title: String(localized: "Time's up"),
                subtitle: Self.format(countdownDuration),
                duration: 8
            )
        )
        if Defaults[.inboxEnabled] {
            NotchInbox.shared.add(InboxItem(
                sourceID: "timer", sourceName: String(localized: "Timer"), symbol: "timer", tint: .orange,
                title: String(localized: "Time's up"), body: Self.format(countdownDuration)))
        }
        countdownRemaining = countdownDuration
    }

    static func format(_ t: TimeInterval, showFraction: Bool = false) -> String {
        let total = max(0, t)
        let h = Int(total) / 3600
        let m = (Int(total) % 3600) / 60
        let s = Int(total) % 60
        var str = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        if showFraction {
            let cs = Int((total - floor(total)) * 100)
            str += String(format: ",%02d", cs)
        }
        return str
    }
}
