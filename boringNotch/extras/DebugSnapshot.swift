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
        if let name = params["view"], let v = views[name] { BoringViewCoordinator.shared.currentView = v }
        if wantsOpen { viewModel?.open() } else if params["view"] == "closed" { viewModel?.close() }
        try? await Task.sleep(for: .seconds(Double(params["wait"] ?? "1.2") ?? 1.2))

        defer { if wantsOpen { viewModel?.close() } }
        guard let window = NSApp.windows.first(where: { ($0 is BoringNotchSkyLightWindow || $0 is BoringNotchWindow) && $0.isVisible }),
              let content = window.contentView else { return nil }
        let rect = content.bounds
        guard let rep = content.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        content.cacheDisplay(in: rect, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
