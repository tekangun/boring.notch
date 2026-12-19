//
//  TabSelectionView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-25.
//

import SwiftUI
import Defaults

struct TabModel: Identifiable {
    let id = UUID()
    let label: String
    let icon: String
    let view: NotchViews
}

let tabs = [
    TabModel(label: "Home", icon: "house.fill", view: .home),
    TabModel(label: "Shelf", icon: "tray.fill", view: .shelf),
    TabModel(label: "Notifications", icon: "bell.fill", view: .inbox),
    TabModel(label: "Clipboard", icon: "list.clipboard.fill", view: .clipboard),
    TabModel(label: "Timer", icon: "timer", view: .timer),
    TabModel(label: "Note", icon: "note.text", view: .notes),
    TabModel(label: "Agents", icon: "sparkle", view: .claude),
]

/// Ayarlarda açık olan sekmeler.
@MainActor
func visibleTabs() -> [TabModel] {
    tabs.filter { tab in
        switch tab.view {
        case .home: return true
        case .shelf: return Defaults[.boringShelf]
        case .inbox: return Defaults[.inboxEnabled]
        case .clipboard: return Defaults[.clipboardEnabled]
        case .timer: return Defaults[.timerEnabled]
        case .notes: return Defaults[.notesEnabled]
        case .claude: return Defaults[.claudeEnabled]
        }
    }
}

@MainActor
var hasExtraTabs: Bool { visibleTabs().count > 2 || (visibleTabs().count == 2 && !Defaults[.boringShelf]) }

struct TabSelectionView: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var claude = ClaudeSessionsManager.shared
    @ObservedObject var inbox = NotchInbox.shared
    @Namespace var animation
    var body: some View {
        let shown = visibleTabs()
        HStack(spacing: 0) {
            ForEach(shown) { tab in
                    TabButton(label: tab.label, icon: tab.icon, selected: coordinator.currentView == tab.view, compact: shown.count > 3) {
                        withAnimation(.smooth) {
                            coordinator.currentView = tab.view
                        }
                    }
                    .frame(height: 26)
                    .foregroundStyle(tab.view == coordinator.currentView ? .white : .gray)
                    .overlay(alignment: .topTrailing) {
                        if tab.view == .claude && claude.attentionCount > 0 {
                            Circle().fill(Color.orange).frame(width: 6, height: 6).offset(x: -6, y: 3)
                        }
                        if tab.view == .inbox && inbox.totalUnread > 0 && coordinator.currentView != .inbox {
                            Circle().fill(Color.red).frame(width: 6, height: 6).offset(x: -6, y: 3)
                        }
                    }
                    .help(String(localized: String.LocalizationValue(tab.label)))
                    .background {
                        if tab.view == coordinator.currentView {
                            Capsule()
                                .fill(coordinator.currentView == tab.view ? Color(nsColor: .secondarySystemFill) : Color.clear)
                                .matchedGeometryEffect(id: "capsule", in: animation)
                        } else {
                            Capsule()
                                .fill(coordinator.currentView == tab.view ? Color(nsColor: .secondarySystemFill) : Color.clear)
                                .matchedGeometryEffect(id: "capsule", in: animation)
                                .hidden()
                        }
                    }
            }
        }
        .clipShape(Capsule())
    }
}

#Preview {
    BoringHeader().environmentObject(BoringViewModel())
}
