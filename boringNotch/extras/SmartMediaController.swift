//
//  SmartMediaController.swift
//  boringNotch (personal fork)
//
//  Listens to Now Playing, Spotify and Apple Music at the same time and keeps
//  each source's last state. The "primary" source is the one shown in the
//  notch: a playing music app beats a browser/video, and a paused music app is
//  remembered (so closing a YouTube tab brings Spotify back instead of nothing).
//  Other playing sources are published as secondary cards.
//

import AppKit
import Combine
import Defaults
import Foundation

/// Secondary sources for the closed-notch card carousel.
@MainActor
final class MediaSourcesHub: ObservableObject {
    static let shared = MediaSourcesHub()
    @Published var secondary: [PlaybackState] = []
    private init() {}
}

final class SmartMediaController: ObservableObject, MediaControllerProtocol {
    private enum Source: Hashable { case nowPlaying, spotify, music }

    private struct Entry {
        var state: PlaybackState
        var lastPlaying: Date
    }

    static let musicApps: Set<String> = ["com.spotify.client", "com.apple.Music"]

    private let nowPlaying: NowPlayingController?
    private let spotify = SpotifyController()
    private let music = AppleMusicController()

    private var entries: [Source: Entry] = [:]
    private var primary: Source?
    private var cancellables = Set<AnyCancellable>()
    private var pollTimer: Timer?
    private let subject = PassthroughSubject<PlaybackState, Never>()

    var playbackStatePublisher: AnyPublisher<PlaybackState, Never> { subject.eraseToAnyPublisher() }

    init(includeNowPlaying: Bool) {
        nowPlaying = includeNowPlaying ? NowPlayingController() : nil

        nowPlaying?.playbackStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.update(.nowPlaying, $0) }
            .store(in: &cancellables)
        spotify.playbackStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.update(.spotify, $0) }
            .store(in: &cancellables)
        music.playbackStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.update(.music, $0) }
            .store(in: &cancellables)

        // Music apps also announce changes, but poll now and then so a quit app
        // or a missed notification doesn't leave stale state.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            self?.poll()
        }
        poll()
    }

    deinit {
        pollTimer?.invalidate()
    }

    private func controller(for source: Source) -> (any MediaControllerProtocol)? {
        switch source {
        case .nowPlaying: return nowPlaying
        case .spotify: return spotify
        case .music: return music
        }
    }

    private var current: (any MediaControllerProtocol)? {
        primary.flatMap { controller(for: $0) } ?? nowPlaying ?? spotify
    }

    /// Something with a track is known (playing or paused).
    private var hasActiveSource: Bool {
        guard let p = primary, let e = entries[p] else { return false }
        return !e.state.title.isEmpty
    }

    /// When idle, play/next/previous go to the app chosen in Settings
    /// (Spotify by default when installed) instead of the system's last player.
    private var commandTarget: (any MediaControllerProtocol)? {
        if hasActiveSource { return current }
        switch Defaults[.idlePlayer].resolved {
        case .spotify: return spotify
        case .appleMusic: return music
        case .system, .automatic: return nowPlaying ?? music
        }
    }

    private func refreshSoon() {
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await self.updatePlaybackInfo()
        }
    }

    private func poll() {
        for (source, ctrl) in [(Source.spotify, spotify as any MediaControllerProtocol), (.music, music)] {
            if ctrl.isActive() {
                Task { await ctrl.updatePlaybackInfo() }
            } else if entries[source] != nil {
                entries[source] = nil
                recompute()
            }
        }
    }

    private func update(_ source: Source, _ state: PlaybackState) {
        var entry = entries[source] ?? Entry(state: state, lastPlaying: .distantPast)
        entry.state = state
        if state.isPlaying { entry.lastPlaying = Date() }
        entries[source] = entry
        recompute()
    }

    /// Now Playing may report Spotify/Music itself; ignore that copy when the
    /// dedicated controller already knows the app.
    private func isDuplicate(_ source: Source, _ entry: Entry) -> Bool {
        guard source == .nowPlaying else { return false }
        switch entry.state.bundleIdentifier {
        case "com.spotify.client": return entries[.spotify] != nil
        case "com.apple.Music": return entries[.music] != nil
        default: return false
        }
    }

    private func score(_ entry: Entry) -> Int {
        let isMusicApp = Self.musicApps.contains(entry.state.bundleIdentifier)
        let hasContent = !entry.state.title.isEmpty
        guard hasContent else { return 0 }
        switch (entry.state.isPlaying, isMusicApp) {
        case (true, true): return 4
        case (true, false): return 3
        case (false, true): return 2
        case (false, false): return 1
        }
    }

    private func recompute() {
        let candidates = entries.filter { !isDuplicate($0.key, $0.value) }
        let best = candidates.max { a, b in
            let sa = score(a.value), sb = score(b.value)
            if sa != sb { return sa < sb }
            if a.key == primary { return false }   // keep the current one on ties
            if b.key == primary { return true }
            return a.value.lastPlaying < b.value.lastPlaying
        }
        primary = best?.key

        let secondary = candidates
            .filter { $0.key != primary && $0.value.state.isPlaying && !$0.value.state.title.isEmpty }
            .sorted { $0.value.lastPlaying > $1.value.lastPlaying }
            .map(\.value.state)
        Task { @MainActor in
            if MediaSourcesHub.shared.secondary != secondary {
                MediaSourcesHub.shared.secondary = secondary
            }
        }

        if let best {
            subject.send(best.value.state)
        } else {
            subject.send(PlaybackState(bundleIdentifier: "", isPlaying: false, title: "", artist: "", album: ""))
        }
    }

    // MARK: MediaControllerProtocol (commands go to the primary source)

    var supportsVolumeControl: Bool { current?.supportsVolumeControl ?? false }
    var supportsFavorite: Bool { current?.supportsFavorite ?? false }

    func setFavorite(_ favorite: Bool) async { await current?.setFavorite(favorite) }
    func play() async {
        if !hasActiveSource, await startIdlePlayer() { return }
        await commandTarget?.play()
    }

    /// When idle and the chosen app (Spotify / Music) isn't running: launch it,
    /// wait until it can take commands, then send "play" until it plays.
    /// Returns false when the system default player should be used instead.
    private func startIdlePlayer() async -> Bool {
        let choice = Defaults[.idlePlayer].resolved
        let source: Source
        let bundle: String
        switch choice {
        case .spotify: source = .spotify; bundle = "com.spotify.client"
        case .appleMusic: source = .music; bundle = "com.apple.Music"
        default: return false
        }
        guard let ctrl = controller(for: source) else { return false }

        if !ctrl.isActive() {
            let launched = await MainActor.run { AppOpener.open(bundleID: bundle) }
            guard launched, await AppOpener.waitUntilRunning(bundle) else { return true }
            // The app needs a moment before its AppleScript dictionary answers.
            try? await Task.sleep(for: .seconds(2.5))
        }
        for _ in 0..<6 {
            await ctrl.play()
            try? await Task.sleep(for: .seconds(1.2))
            await ctrl.updatePlaybackInfo()
            if entries[source]?.state.isPlaying == true { break }
        }
        return true
    }
    func pause() async { await current?.pause() }
    func seek(to time: Double) async { await current?.seek(to: time) }
    func nextTrack() async { await commandTarget?.nextTrack() }
    func previousTrack() async { await commandTarget?.previousTrack() }
    func togglePlay() async {
        if !hasActiveSource, await startIdlePlayer() { return }
        await commandTarget?.togglePlay()
    }
    func toggleShuffle() async { await current?.toggleShuffle() }
    func toggleRepeat() async { await current?.toggleRepeat() }
    func setVolume(_ level: Double) async { await current?.setVolume(level) }

    func isActive() -> Bool {
        (nowPlaying?.isActive() ?? false) || spotify.isActive() || music.isActive()
    }

    func updatePlaybackInfo() async {
        await nowPlaying?.updatePlaybackInfo()
        if spotify.isActive() { await spotify.updatePlaybackInfo() }
        if music.isActive() { await music.updatePlaybackInfo() }
    }
}
