//
//  AccessibilityReaders.swift
//  BoringNotchXPCHelper (personal fork)
//
//  Reads app badge counts from the Dock and visible Notification Center
//  banners through the Accessibility API. Results are returned as JSON strings.
//

import AppKit
import ApplicationServices
import Foundation

private func axValue(_ el: AXUIElement, _ attr: String) -> AnyObject? {
    var value: AnyObject?
    guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else { return nil }
    return value
}

private func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    (axValue(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

private func axString(_ el: AXUIElement, _ attr: String) -> String? {
    axValue(el, attr) as? String
}

private func jsonString(_ obj: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: obj),
          let s = String(data: data, encoding: .utf8) else { return "[]" }
    return s
}

extension BoringNotchXPCHelper {
    @objc func dockBadges(with reply: @escaping (String) -> Void) {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { reply("[]"); return }

        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var result: [[String: String]] = []
        for list in axChildren(app) where axString(list, kAXRoleAttribute) == kAXListRole {
            for item in axChildren(list) {
                guard axString(item, kAXSubroleAttribute) == "AXApplicationDockItem",
                      let badge = axString(item, "AXStatusLabel"), !badge.isEmpty
                else { continue }
                var entry = ["title": axString(item, kAXTitleAttribute) ?? "", "badge": badge]
                if let url = axValue(item, kAXURLAttribute) as? URL,
                   let bundleID = Bundle(url: url)?.bundleIdentifier {
                    entry["bundle"] = bundleID
                }
                result.append(entry)
            }
        }
        reply(jsonString(result))
    }

    @objc func notificationBanners(with reply: @escaping (String) -> Void) {
        guard AXIsProcessTrusted(),
              let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first
        else { reply("[]"); return }

        let app = AXUIElementCreateApplication(nc.processIdentifier)
        var banners: [[String: Any]] = []

        // Each banner is a group whose subrole mentions "Notification"; collect its texts.
        func collectTexts(_ el: AXUIElement, depth: Int, into texts: inout [String]) {
            guard depth < 12 else { return }
            let role = axString(el, kAXRoleAttribute)
            if role == kAXStaticTextRole, let v = axString(el, kAXValueAttribute), !v.isEmpty {
                texts.append(v)
            }
            for c in axChildren(el) { collectTexts(c, depth: depth + 1, into: &texts) }
        }

        func walk(_ el: AXUIElement, depth: Int) {
            guard depth < 14 else { return }
            let subrole = axString(el, kAXSubroleAttribute) ?? ""
            if subrole.localizedCaseInsensitiveContains("notification") {
                var texts: [String] = []
                collectTexts(el, depth: 0, into: &texts)
                let desc = axString(el, kAXDescriptionAttribute) ?? ""
                if !texts.isEmpty || !desc.isEmpty {
                    banners.append(["texts": texts, "description": desc, "subrole": subrole])
                }
                return
            }
            for c in axChildren(el) { walk(c, depth: depth + 1) }
        }

        let windows = (axValue(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        for w in windows { walk(w, depth: 0) }
        reply(jsonString(banners))
    }
}
