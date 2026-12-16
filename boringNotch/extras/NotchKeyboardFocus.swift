//
//  NotchKeyboardFocus.swift
//  boringNotch (kişisel çatal)
//
//  Çentik penceresi normalde klavye odağı almaz. Hızlı not sekmesi açıkken
//  geçici olarak alabilmesini sağlar; kapanınca odağı önceki uygulamaya bırakır.
//

import AppKit

@MainActor
final class NotchKeyboardFocus {
    static let shared = NotchKeyboardFocus()
    private init() {}

    var allowsKey = false

    func release() {
        allowsKey = false
        let notchWindows = NSApp.windows.filter { $0 is BoringNotchSkyLightWindow || $0 is BoringNotchWindow }
        guard notchWindows.contains(where: { $0.isKeyWindow }) else { return }
        notchWindows.forEach { $0.makeFirstResponder(nil) }
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            front.activate()
        }
    }
}
