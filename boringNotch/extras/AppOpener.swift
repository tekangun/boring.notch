//
//  AppOpener.swift
//  boringNotch (personal fork)
//
//  Bringing another app to the front from an accessory app: NSRunningApplication
//  .activate() is ignored by recent macOS (cooperative activation), so open the
//  app through NSWorkspace, which also launches it when it isn't running.
//

import AppKit

@MainActor
enum AppOpener {
    /// Claude desktop apps, per Claude configuration.
    static let claudePersonalApps = ["com.tekangun.claude-kisisel", "com.anthropic.claudefordesktop"]
    static let claudeWorkApps = ["com.tekangun.claude-is"]
    static let antigravityApps = ["com.google.antigravity"]
    static let chatgptApps = ["com.openai.codex", "com.openai.chat"]

    @discardableResult
    static func open(bundleID: String) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
        return true
    }

    /// Opens the first app of the list that is installed.
    @discardableResult
    static func openFirst(_ bundleIDs: [String]) -> Bool {
        for id in bundleIDs where open(bundleID: id) { return true }
        return false
    }

    /// Wait until an app is running (used before sending AppleScript commands).
    static func waitUntilRunning(_ bundleID: String, timeout: TimeInterval = 15) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains(where: { $0.isFinishedLaunching }) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return false
    }
}
