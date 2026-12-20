//
//  NotchBannerCenter.swift
//  boringNotch (kişisel çatal)
//
//  Kapalı çentikte kısa süreli bildirim şeridi (Claude, zamanlayıcı...).
//

import Defaults
import SwiftUI

struct NotchBanner: Identifiable, Equatable {
    let id = UUID()
    var key: String? = nil          // aynı anahtarlı şerit yenisiyle değiştirilir
    var icon: String
    var tint: Color
    var title: String
    var subtitle: String
    var detail: String? = nil
    var badge: String? = nil
    var appBundleID: String? = nil  // show this app's icon instead of the symbol
    var duration: TimeInterval = 6
    var openView: NotchViews? = nil // tab to open when there is no action
    var action: (@MainActor () -> Void)? = nil  // e.g. open the source app
    var buttons: [NotchBannerButton] = []       // e.g. Allow / Deny for a permission request

    static func == (lhs: NotchBanner, rhs: NotchBanner) -> Bool { lhs.id == rhs.id }
}

struct NotchBannerButton: Identifiable {
    let id = UUID()
    var title: String
    var tint: Color
    var action: @MainActor () -> Void
}

@MainActor
final class NotchBannerCenter: ObservableObject {
    static let shared = NotchBannerCenter()

    @Published private(set) var current: NotchBanner?
    private var queue: [NotchBanner] = []
    private var hideTask: Task<Void, Never>?

    private init() {}

    func show(_ banner: NotchBanner) {
        if let key = banner.key {
            queue.removeAll { $0.key == key }
            if current?.key == key {
                present(banner)
                return
            }
        }
        if current == nil {
            present(banner)
        } else {
            queue.append(banner)
            if queue.count > 6 { queue.removeFirst(queue.count - 6) }
        }
    }

    func dismiss(key: String) {
        queue.removeAll { $0.key == key }
        if current?.key == key { next() }
    }

    func dismissCurrent() { next() }

    func dismissAll(appBundleID: String) {
        queue.removeAll { $0.appBundleID == appBundleID }
        if current?.appBundleID == appBundleID { next() }
    }

    private func present(_ banner: NotchBanner) {
        hideTask?.cancel()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { current = banner }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.effectiveDuration(for: banner)))
            guard !Task.isCancelled else { return }
            self?.next()
        }
    }

    /// Tam ekranda video izlenirken şerit yalnız kısa bir an görünür.
    private static func effectiveDuration(for banner: NotchBanner) -> TimeInterval {
        let fullscreen = Defaults[.hideCompletelyInFullscreen]
            && Defaults[.hideNotchOption] != .never
            && FullscreenMediaDetector.shared.fullscreenStatus.values.contains(true)
        return fullscreen ? min(banner.duration, Defaults[.fullscreenBannerDuration]) : banner.duration
    }

    private func next() {
        hideTask?.cancel()
        if queue.isEmpty {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { current = nil }
        } else {
            present(queue.removeFirst())
        }
    }
}
