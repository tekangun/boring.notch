//
//  ContentView.swift
//  boringNotchApp
//
//  Created by Harsh Vardhan Goswami  on 02/08/24
//  Modified by Richard Kunkli on 24/08/2024.
//

import AVFoundation
import Combine
import Defaults
import KeyboardShortcuts
import SwiftUI
import SwiftUIIntrospect

@MainActor
struct ContentView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var webcamManager = WebcamManager.shared

    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    @ObservedObject var brightnessManager = BrightnessManager.shared
    @ObservedObject var volumeManager = VolumeManager.shared
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false
    @State private var anyDropDebounceTask: Task<Void, Never>?

    @State private var gestureProgress: CGFloat = .zero

    @State private var haptics: Bool = false

    @Namespace var albumArtNamespace

    @Default(.useMusicVisualizer) var useMusicVisualizer

    @Default(.showNotHumanFace) var showNotHumanFace
    @Default(.showSongTitleInClosedNotch) var showSongTitleInClosedNotch
    @Default(.showArtistInClosedNotch) var showArtistInClosedNotch
    @Default(.closedNotchTitleWidth) var closedNotchTitleWidth
    @Default(.closedTitlePlacement) var closedTitlePlacement
    @Default(.closedNotchCenterExtra) var closedNotchCenterExtra
    @Default(.timerShowInClosedNotch) var timerShowInClosedNotch
    @ObservedObject var bannerCenter = NotchBannerCenter.shared
    @Default(.autoHideWhenIdle) var autoHideWhenIdle
    @Default(.autoHideDelay) var autoHideDelay
    @Default(.autoHideOnlyWithoutCamera) var autoHideOnlyWithoutCamera
    @Default(.autoHideStyle) var autoHideStyle
    @Default(.autoHideFadeOpacity) var autoHideFadeOpacity
    @Default(.hideCompletelyInFullscreen) var hideCompletelyInFullscreen
    @Default(.inboxEnabled) var inboxEnabled
    @ObservedObject var inbox = NotchInbox.shared
    @State private var idleHidden = false
    @State private var idleHideTask: Task<Void, Never>?
    @ObservedObject var timerManager = TimerManager.shared

    // Shared interactive spring for movement/resizing to avoid conflicting animations
    private let animationSpring = Animation.interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)

    private let extendedHoverPadding: CGFloat = 30
    private let zeroHeightHoverPadding: CGFloat = 10

    private var topCornerRadius: CGFloat {
       ((vm.notchState == .open) && Defaults[.cornerRadiusScaling])
                ? cornerRadiusInsets.opened.top
                : cornerRadiusInsets.closed.top
    }

    private var currentNotchShape: NotchShape {
        NotchShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: ((vm.notchState == .open) && Defaults[.cornerRadiusScaling])
                ? cornerRadiusInsets.opened.bottom
                : cornerRadiusInsets.closed.bottom
        )
    }

    private var computedChinWidth: CGFloat {
        var chinWidth: CGFloat = vm.closedNotchSize.width

        if coordinator.expandingView.type == .battery && coordinator.expandingView.show
            && vm.notchState == .closed && Defaults[.showPowerStatusNotifications]
        {
            chinWidth = 640
        } else if (!coordinator.expandingView.show || coordinator.expandingView.type == .music)
            && vm.notchState == .closed && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed
        {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
            if showsClosedSongTitle {
                chinWidth += 2 * (closedNotchTitleWidth + 8)
            } else if showsCenterSongTitle {
                chinWidth += closedNotchCenterExtra
            }
            if showsInboxCount {
                chinWidth += inboxPillSlot
            }
        } else if !coordinator.expandingView.show && vm.notchState == .closed
            && (!musicManager.isPlaying && musicManager.isPlayerIdle) && Defaults[.showNotHumanFace]
            && !vm.hideOnClosed
        {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
        }

        if bannerCenter.current != nil && vm.notchState == .closed && bannerAllowedWhenClosed {
            chinWidth = max(chinWidth, vm.closedNotchSize.width + 300)
        }

        return chinWidth
    }

    /// Kapalı çentikte albüm kapağının yanında şarkı adı gösterilecek mi?
    private var songTitleAllowed: Bool {
        showSongTitleInClosedNotch
            && !(coordinator.expandingView.show && coordinator.expandingView.type == .music
                 && Defaults[.sneakPeekStyles] == .inline)
    }

    /// Tam ekran video modu: çentik kapalıyken tamamen görünmez.
    private var fullscreenVideoMode: Bool {
        vm.hideOnClosed && hideCompletelyInFullscreen
    }

    /// Kapalı çentikte bildirim şeridi gösterilebilir mi? (tam ekran video modunda da evet)
    private var bannerAllowedWhenClosed: Bool {
        !vm.hideOnClosed || fullscreenVideoMode
    }

    /// Tam ekranda video izlenirken çentik tamamen gizli (bildirim yokken).
    private var fullscreenHidden: Bool {
        fullscreenVideoMode && vm.notchState == .closed && bannerCenter.current == nil
    }

    /// Çentikte gösterilecek etkin bir şey var mı? (yoksa otomatik gizlenir)
    private var hasActiveContent: Bool {
        if vm.notchState == .open || isHovering || coordinator.helloAnimationRunning { return true }
        if bannerCenter.current != nil || coordinator.sneakPeek.show || coordinator.expandingView.show { return true }
        if coordinator.musicLiveActivityEnabled && (musicManager.isPlaying || !musicManager.isPlayerIdle) { return true }
        if showsClosedTimer { return true }
        if vm.dragDetectorTargeting || vm.generalDropTargeting { return true }
        return false
    }

    @ObservedObject var mediaHub = MediaSourcesHub.shared

    private var centerAreaWidth: CGFloat {
        vm.closedNotchSize.width - cornerRadiusInsets.closed.top + closedNotchCenterExtra
    }

    /// The running timer can sit next to the song (right side or wide middle area).
    private var timerFitsInline: Bool {
        if showsClosedSongTitle { return true }
        if showsCenterSongTitle { return centerAreaWidth >= 200 }
        return false
    }

    enum ClosedCard: Equatable {
        case music
        case media(PlaybackState)
        case timer
    }

    /// Cards that rotate in the closed notch: main music first, then other
    /// playing media and a timer that doesn't fit next to the song.
    private var closedCards: [ClosedCard] {
        var cards: [ClosedCard] = [.music]
        for m in mediaHub.secondary.prefix(2) { cards.append(.media(m)) }
        if showsClosedTimer && !timerFitsInline { cards.append(.timer) }
        return cards
    }

    /// Main card stays 8 s, others 4 s each.
    private func carouselIndex(at date: Date, count: Int) -> Int {
        guard count > 1 else { return 0 }
        let main = 8.0, other = 4.0
        let cycle = main + other * Double(count - 1)
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
        return t < main ? 0 : min(count - 1, 1 + Int((t - main) / other))
    }

    private let inboxPillWidth: CGFloat = 26
    private var inboxPillSlot: CGFloat { inboxPillWidth + 6 }

    /// Closed notch currently shows the music live activity (carousel).
    private var musicActivityVisible: Bool {
        vm.notchState == .closed && !vm.hideOnClosed && bannerCenter.current == nil
            && !(coordinator.expandingView.type == .battery && coordinator.expandingView.show && Defaults[.showPowerStatusNotifications])
            && !(coordinator.sneakPeek.show && Defaults[.inlineHUD] && coordinator.sneakPeek.type != .music && coordinator.sneakPeek.type != .battery)
            && (!coordinator.expandingView.show || coordinator.expandingView.type == .music)
            && (musicManager.isPlaying || !musicManager.isPlayerIdle) && coordinator.musicLiveActivityEnabled
    }

    /// The unread pill only grows the notch to the right: shift the whole notch
    /// by half the slot so the music card and the middle stay where they were.
    private var inboxShift: CGFloat {
        (showsInboxCount && musicActivityVisible) ? inboxPillSlot / 2 : 0
    }

    /// Unread notifications accumulate on the right side of the closed notch.
    private var showsInboxCount: Bool {
        inboxEnabled && inbox.totalUnread > 0
    }

    private var autoHideApplies: Bool {
        autoHideWhenIdle && !(autoHideOnlyWithoutCamera && screenHasPhysicalNotch)
    }

    private func updateIdleHidden() {
        idleHideTask?.cancel()
        if hasActiveContent || !autoHideApplies {
            if idleHidden { withAnimation(.easeOut(duration: 0.25)) { idleHidden = false } }
            return
        }
        idleHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(autoHideDelay))
            guard !Task.isCancelled, !hasActiveContent, autoHideApplies else { return }
            withAnimation(.easeInOut(duration: 0.4)) { idleHidden = true }
        }
    }

    private func wakeForNotification() {
        guard autoHideApplies else { return }
        if idleHidden {
            withAnimation(.easeOut(duration: 0.25)) { idleHidden = false }
        }
        updateIdleHidden()
    }

    /// Ekranda fiziksel çentik (kamera) var mı?
    private var screenHasPhysicalNotch: Bool {
        let screen = vm.screenUUID.flatMap { NSScreen.screen(withUUID: $0) } ?? NSScreen.main
        return (screen?.safeAreaInsets.top ?? 0) > 0
    }

    private var effectiveTitlePlacement: ClosedTitlePlacement {
        switch closedTitlePlacement {
        case .automatic: return screenHasPhysicalNotch ? .sides : .center
        default: return closedTitlePlacement
        }
    }

    /// Şarkı adı kamera çentiğinin yanlarında (alan genişler).
    private var showsClosedSongTitle: Bool {
        songTitleAllowed && effectiveTitlePlacement == .sides
    }

    /// Şarkı adı ortadaki alanda, sığmazsa kayarak (çentiksiz ekranlar).
    private var showsCenterSongTitle: Bool {
        songTitleAllowed && effectiveTitlePlacement == .center
    }

    private var showsClosedTimer: Bool {
        timerShowInClosedNotch && Defaults[.timerEnabled] && timerManager.anythingRunning
    }

    var body: some View {
        // Calculate scale based on gesture progress only
        let gestureScale: CGFloat = {
            guard gestureProgress != 0 else { return 1.0 }
            let scaleFactor = 1.0 + gestureProgress * 0.01
            return max(0.6, scaleFactor)
        }()
        
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                let mainLayout = NotchLayout()
                    .frame(alignment: .top)
                    .padding(
                        .horizontal,
                        vm.notchState == .open
                        ? Defaults[.cornerRadiusScaling]
                        ? (cornerRadiusInsets.opened.top) : (cornerRadiusInsets.opened.bottom)
                        : cornerRadiusInsets.closed.bottom
                    )
                    .padding([.horizontal, .bottom], vm.notchState == .open ? 12 : 0)
                    .background(.black)
                    .clipShape(currentNotchShape)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(.black)
                            .frame(height: 1)
                            .padding(.horizontal, topCornerRadius)
                    }
                    .shadow(
                        color: ((vm.notchState == .open || isHovering) && Defaults[.enableShadow])
                            ? .black.opacity(0.7) : .clear, radius: Defaults[.cornerRadiusScaling] ? 6 : 4
                    )
                    .padding(
                        .bottom,
                        vm.effectiveClosedNotchHeight == 0 ? 10 : 0
                    )
                
                mainLayout
                    .compositingGroup()
                    .offset(x: inboxShift)
                    .animation(.smooth, value: inboxShift)
                    .opacity(idleHidden ? (autoHideStyle == .hide ? 0.001 : autoHideFadeOpacity) : 1)
                    .scaleEffect(idleHidden && autoHideStyle == .hide ? 0.85 : 1, anchor: .top)
                    .onChange(of: hasActiveContent, initial: true) { _, _ in updateIdleHidden() }
                    .onChange(of: autoHideWhenIdle) { _, _ in updateIdleHidden() }
                    .onChange(of: autoHideOnlyWithoutCamera) { _, _ in updateIdleHidden() }
                    .onChange(of: autoHideDelay) { _, _ in updateIdleHidden() }
                    .onChange(of: inbox.totalUnread) { old, new in
                        if new > old { wakeForNotification() }
                    }
                    .frame(height: vm.notchState == .open ? vm.notchSize.height : nil)
                    .conditionalModifier(true) { view in
                        let openAnimation = Animation.spring(response: 0.42, dampingFraction: 0.8, blendDuration: 0)
                        let closeAnimation = Animation.spring(response: 0.45, dampingFraction: 1.0, blendDuration: 0)
                        
                        return view
                            .animation(vm.notchState == .open ? openAnimation : closeAnimation, value: vm.notchState)
                            .animation(.smooth, value: gestureProgress)
                    }
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        handleHover(hovering)
                    }
                    .onTapGesture {
                        doOpen()
                    }
                    .conditionalModifier(Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .down) { translation, phase in
                                handleDownGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(Defaults[.closeGestureEnabled] && Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .up) { translation, phase in
                                handleUpGesture(translation: translation, phase: phase)
                            }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .sharingDidFinish)) { _ in
                        if vm.notchState == .open && !isHovering && !vm.isBatteryPopoverActive {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if self.vm.notchState == .open && !self.isHovering && !self.vm.isBatteryPopoverActive && !SharingStateManager.shared.preventNotchClose {
                                        self.vm.close()
                                    }
                                }
                            }
                        }
                    }
                    .onChange(of: vm.notchState) { _, newState in
                        if newState == .closed && isHovering {
                            withAnimation {
                                isHovering = false
                            }
                        }
                    }
                    .onChange(of: vm.isBatteryPopoverActive) {
                        if !vm.isBatteryPopoverActive && !isHovering && vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if !self.vm.isBatteryPopoverActive && !self.isHovering && self.vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                                        self.vm.close()
                                    }
                                }
                            }
                        }
                    }
                    .sensoryFeedback(.alignment, trigger: haptics)
                    .contextMenu {
                        Button("Settings") {
                            DispatchQueue.main.async {
                                SettingsWindowController.shared.showWindow()
                            }
                        }
                        .keyboardShortcut(KeyEquivalent(","), modifiers: .command)
                        //                    Button("Edit") { // Doesnt work....
                        //                        let dn = DynamicNotch(content: EditPanelView())
                        //                        dn.toggle()
                        //                    }
                        //                    .keyboardShortcut("E", modifiers: .command)
                    }
                if vm.chinHeight > 0 {
                    Rectangle()
                        .fill(Color.black.opacity(0.01))
                        .frame(width: computedChinWidth, height: vm.chinHeight)
                }
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: windowSize.width, maxHeight: windowSize.height, alignment: .top)
        .compositingGroup()
        .opacity(fullscreenHidden ? 0 : 1)
        .allowsHitTesting(!fullscreenHidden)
        .animation(.easeInOut(duration: 0.3), value: fullscreenHidden)
        .onChange(of: bannerCenter.current != nil, initial: true) { _, active in
            vm.bannerActive = active
        }
        .scaleEffect(
            x: gestureScale,
            y: gestureScale,
            anchor: .top
        )
        .animation(.smooth, value: gestureProgress)
        .background(dragDetector)
        .preferredColorScheme(.dark)
        .environmentObject(vm)
        .onChange(of: vm.anyDropZoneTargeting) { _, isTargeted in
            anyDropDebounceTask?.cancel()

            if isTargeted {
                if vm.notchState == .closed {
                    coordinator.currentView = .shelf
                    doOpen()
                }
                return
            }

            anyDropDebounceTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }

                if vm.dropEvent {
                    vm.dropEvent = false
                    return
                }

                vm.dropEvent = false
                if !SharingStateManager.shared.preventNotchClose {
                    vm.close()
                }
            }
        }
    }

    /// Açıkken içerik genişliği sabit: sekme değişince çentik genişliği değişmez.
    private var openContentWidth: CGFloat {
        let side = Defaults[.cornerRadiusScaling] ? cornerRadiusInsets.opened.top : cornerRadiusInsets.opened.bottom
        return max(200, vm.notchSize.width - 2 * side - 24)
    }

    @ViewBuilder
    func NotchLayout() -> some View {
        VStack(alignment: .leading) {
            VStack(alignment: .leading) {
                if coordinator.helloAnimationRunning {
                    Spacer()
                    HelloAnimation(onFinish: {
                        vm.closeHello()
                    }).frame(
                        width: getClosedNotchSize().width,
                        height: 80
                    )
                    .padding(.top, 40)
                    Spacer()
                } else {
                    if let banner = bannerCenter.current, vm.notchState == .closed && bannerAllowedWhenClosed {
                        ClosedNotchBannerView(
                            banner: banner,
                            notchWidth: vm.closedNotchSize.width,
                            height: vm.effectiveClosedNotchHeight
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            bannerCenter.dismissCurrent()
                            if let action = banner.action {
                                action()
                            } else {
                                if let view = banner.openView { coordinator.currentView = view }
                                doOpen()
                            }
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
                    } else if coordinator.expandingView.type == .battery && coordinator.expandingView.show
                        && vm.notchState == .closed && Defaults[.showPowerStatusNotifications]
                    {
                        HStack(spacing: 0) {
                            HStack {
                                Text(batteryModel.statusText)
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                            }

                            Rectangle()
                                .fill(.black)
                                .frame(width: vm.closedNotchSize.width + 10)

                            HStack {
                                BoringBatteryView(
                                    batteryWidth: 30,
                                    isCharging: batteryModel.isCharging,
                                    isInLowPowerMode: batteryModel.isInLowPowerMode,
                                    isPluggedIn: batteryModel.isPluggedIn,
                                    levelBattery: batteryModel.levelBattery,
                                    isForNotification: true
                                )
                            }
                            .frame(width: 76, alignment: .trailing)
                        }
                        .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
                      } else if coordinator.sneakPeek.show && Defaults[.inlineHUD] && (coordinator.sneakPeek.type != .music) && (coordinator.sneakPeek.type != .battery) && vm.notchState == .closed {
                          InlineHUD(type: $coordinator.sneakPeek.type, value: $coordinator.sneakPeek.value, icon: $coordinator.sneakPeek.icon, hoverAnimation: $isHovering, gestureProgress: $gestureProgress)
                              .transition(.opacity)
                      } else if (!coordinator.expandingView.show || coordinator.expandingView.type == .music) && vm.notchState == .closed && (musicManager.isPlaying || !musicManager.isPlayerIdle) && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed {
                          ClosedMusicCarousel()
                              .frame(alignment: .center)
                      } else if !coordinator.expandingView.show && vm.notchState == .closed && showsClosedTimer && !vm.hideOnClosed {
                          ClosedNotchTimerView(notchWidth: vm.closedNotchSize.width - 20, height: vm.effectiveClosedNotchHeight)
                      } else if !coordinator.expandingView.show && vm.notchState == .closed && showsInboxCount && !vm.hideOnClosed {
                          ClosedNotchInboxView(notchWidth: vm.closedNotchSize.width - 20, height: vm.effectiveClosedNotchHeight)
                              .contentShape(Rectangle())
                              .onTapGesture {
                                  coordinator.currentView = .inbox
                                  doOpen()
                              }
                              .transition(.opacity)
                      } else if !coordinator.expandingView.show && vm.notchState == .closed && (!musicManager.isPlaying && musicManager.isPlayerIdle) && Defaults[.showNotHumanFace] && !vm.hideOnClosed  {
                          BoringFaceAnimation()
                       } else if vm.notchState == .open {
                           BoringHeader()
                               .frame(height: max(24, vm.effectiveClosedNotchHeight))
                               .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
                       } else {
                           Rectangle().fill(.clear).frame(width: vm.closedNotchSize.width - 20, height: vm.effectiveClosedNotchHeight)
                       }

                      if coordinator.sneakPeek.show {
                          if (coordinator.sneakPeek.type != .music) && (coordinator.sneakPeek.type != .battery) && !Defaults[.inlineHUD] && vm.notchState == .closed {
                              SystemEventIndicatorModifier(
                                  eventType: $coordinator.sneakPeek.type,
                                  value: $coordinator.sneakPeek.value,
                                  icon: $coordinator.sneakPeek.icon,
                                  sendEventBack: { newVal in
                                      switch coordinator.sneakPeek.type {
                                      case .volume:
                                          VolumeManager.shared.setAbsolute(Float32(newVal))
                                      case .brightness:
                                          BrightnessManager.shared.setAbsolute(value: Float32(newVal))
                                      default:
                                          break
                                      }
                                  }
                              )
                              .padding(.bottom, 10)
                              .padding(.leading, 4)
                              .padding(.trailing, 8)
                          }
                          // Old sneak peek music
                          else if coordinator.sneakPeek.type == .music {
                              if vm.notchState == .closed && !vm.hideOnClosed && Defaults[.sneakPeekStyles] == .standard && !showSongTitleInClosedNotch {
                                  HStack(alignment: .center) {
                                      Image(systemName: "music.note")
                                      GeometryReader { geo in
                                          MarqueeText(.constant(musicManager.songTitle + " - " + musicManager.artistName),  textColor: Defaults[.playerColorTinting] ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6) : .gray, minDuration: 1, frameWidth: geo.size.width)
                                      }
                                  }
                                  .foregroundStyle(.gray)
                                  .padding(.bottom, 10)
                              }
                          }
                      }
                  }
              }
              .conditionalModifier((coordinator.sneakPeek.show && (coordinator.sneakPeek.type == .music) && vm.notchState == .closed && !vm.hideOnClosed && Defaults[.sneakPeekStyles] == .standard && !showSongTitleInClosedNotch) || (coordinator.sneakPeek.show && (coordinator.sneakPeek.type != .music) && (vm.notchState == .closed))) { view in
                  view
                      .fixedSize()
              }
              .zIndex(2)
            if vm.notchState == .open {
                VStack {
                    switch coordinator.currentView {
                    case .home:
                        NotchHomeView(albumArtNamespace: albumArtNamespace)
                    case .shelf:
                        ShelfView()
                    case .inbox:
                        InboxView()
                    case .clipboard:
                        ClipboardHistoryView()
                    case .timer:
                        TimerTabView()
                    case .notes:
                        QuickNoteView()
                    case .claude:
                        ClaudeSessionsView()
                    }
                }
                .transition(
                    .scale(scale: 0.8, anchor: .top)
                    .combined(with: .opacity)
                    .animation(.smooth(duration: 0.35))
                )
                .zIndex(1)
                .allowsHitTesting(vm.notchState == .open)
                .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
            }
        }
        .frame(width: vm.notchState == .open ? openContentWidth : nil, alignment: .leading)
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], delegate: GeneralDropTargetDelegate(isTargeted: $vm.generalDropTargeting))
    }

    @ViewBuilder
    func BoringFaceAnimation() -> some View {
        HStack {
            HStack {
                Rectangle()
                    .fill(.clear)
                    .frame(
                        width: max(0, vm.effectiveClosedNotchHeight - 12),
                        height: max(0, vm.effectiveClosedNotchHeight - 12)
                    )
                Rectangle()
                    .fill(.black)
                    .frame(width: vm.closedNotchSize.width - 20)
                MinimalFaceFeatures()
            }
        }.frame(
            height: vm.effectiveClosedNotchHeight,
            alignment: .center
        )
    }

    @ViewBuilder
    func ClosedMusicCarousel() -> some View {
        ClosedMusicCards()
            .padding(.trailing, showsInboxCount ? inboxPillSlot : 0)
            .overlay(alignment: .trailing) {
                if showsInboxCount {
                    InboxCountPill(count: inbox.totalUnread)
                        .frame(width: inboxPillWidth)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            coordinator.currentView = .inbox
                            doOpen()
                        }
                        .transition(.scale.combined(with: .opacity))
                }
            }
    }

    @ViewBuilder
    func ClosedMusicCards() -> some View {
        let cards = closedCards
        if cards.count <= 1 {
            MusicLiveActivity()
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let idx = carouselIndex(at: context.date, count: cards.count)
                ZStack {
                    closedCardView(cards[idx])
                        .id(idx)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .move(edge: .top).combined(with: .opacity)))
                }
                .frame(height: vm.effectiveClosedNotchHeight)
                .clipped()
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: idx)
            }
        }
    }

    @ViewBuilder
    private func closedCardView(_ card: ClosedCard) -> some View {
        switch card {
        case .music:
            MusicLiveActivity()
        case .media(let state):
            SecondaryMediaCard(state)
        case .timer:
            ClosedNotchTimerView(notchWidth: vm.closedNotchSize.width - 20, height: vm.effectiveClosedNotchHeight)
        }
    }

    /// Another source that is also playing (e.g. a browser video behind Spotify).
    @ViewBuilder
    private func SecondaryMediaCard(_ state: PlaybackState) -> some View {
        let side = max(0, vm.effectiveClosedNotchHeight - 12)
        let text = state.artist.isEmpty ? state.title : state.title + " · " + state.artist
        HStack {
            HStack(spacing: 8) {
                SourceIcon(bundleID: state.bundleIdentifier.isEmpty ? nil : state.bundleIdentifier,
                           symbol: "play.rectangle.fill", size: side)
                if showsClosedSongTitle {
                    MarqueeText(.constant(state.title), font: .system(size: 12, weight: .semibold),
                                nsFont: .subheadline, textColor: .white, minDuration: 2,
                                frameWidth: closedNotchTitleWidth)
                        .frame(width: closedNotchTitleWidth, height: 16)
                }
            }
            Rectangle()
                .fill(.black)
                .overlay {
                    if showsCenterSongTitle {
                        MarqueeText(.constant(text), font: .system(size: 12, weight: .semibold),
                                    nsFont: .subheadline, textColor: .white, minDuration: 2,
                                    frameWidth: max(40, centerAreaWidth - 12))
                            .frame(width: max(40, centerAreaWidth - 12), height: 16)
                    }
                }
                .frame(width: vm.closedNotchSize.width - cornerRadiusInsets.closed.top
                       + (showsCenterSongTitle ? closedNotchCenterExtra : 0))
            HStack(spacing: 8) {
                if showsClosedSongTitle {
                    Text(state.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.gray)
                        .lineLimit(1)
                        .frame(width: closedNotchTitleWidth, alignment: .trailing)
                }
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.gray)
                    .frame(width: side, height: side)
            }
        }
        .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
    }

    @ViewBuilder
    func MusicLiveActivity() -> some View {
        HStack {
          HStack(spacing: 8) {
            Image(nsImage: musicManager.albumArt)
                .resizable()
                .clipped()
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed)
                )
                .matchedGeometryEffect(id: "albumArt", in: albumArtNamespace)
                .frame(
                    width: max(0, vm.effectiveClosedNotchHeight - 12),
                    height: max(0, vm.effectiveClosedNotchHeight - 12)
                )

            if showsClosedSongTitle {
                MarqueeText(
                    .constant(musicManager.songTitle),
                    font: .system(size: 12, weight: .semibold),
                    nsFont: .subheadline,
                    textColor: Defaults[.playerColorTinting]
                        ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.7)
                        : .white,
                    minDuration: 2,
                    frameWidth: closedNotchTitleWidth
                )
                .frame(width: closedNotchTitleWidth, height: 16)
                .transition(.opacity)
            }
          }

            Rectangle()
                .fill(.black)
                .overlay(
                    HStack(alignment: .top) {
                        if coordinator.expandingView.show
                            && coordinator.expandingView.type == .music
                        {
                            MarqueeText(
                                .constant(musicManager.songTitle),
                                textColor: Defaults[.coloredSpectrogram]
                                    ? Color(nsColor: musicManager.avgColor) : Color.gray,
                                minDuration: 0.4,
                                frameWidth: 100
                            )
                            .opacity(
                                (coordinator.expandingView.show
                                    && Defaults[.sneakPeekStyles] == .inline)
                                    ? 1 : 0
                            )
                            Spacer(minLength: vm.closedNotchSize.width)
                            // Song Artist
                            Text(musicManager.artistName)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .foregroundStyle(
                                    Defaults[.coloredSpectrogram]
                                        ? Color(nsColor: musicManager.avgColor)
                                        : Color.gray
                                )
                                .opacity(
                                    (coordinator.expandingView.show
                                        && coordinator.expandingView.type == .music
                                        && Defaults[.sneakPeekStyles] == .inline)
                                        ? 1 : 0
                                )
                        }
                    }
                )
                .overlay {
                    if showsCenterSongTitle {
                        let centerWidth = vm.closedNotchSize.width - cornerRadiusInsets.closed.top + closedNotchCenterExtra
                        let timerFits = centerWidth >= 200
                        if showsClosedTimer && timerFits {
                            HStack(spacing: 6) {
                                if timerFits {
                                    MarqueeText(
                                        .constant(musicManager.songTitle),
                                        font: .system(size: 12, weight: .semibold),
                                        nsFont: .subheadline,
                                        textColor: Defaults[.playerColorTinting]
                                            ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.7)
                                            : .white,
                                        minDuration: 2,
                                        frameWidth: max(40, centerWidth - 12 - 76)
                                    )
                                    .frame(width: max(40, centerWidth - 12 - 76), height: 16)
                                }
                                Label(timerManager.closedDisplayText, systemImage: timerManager.countdownRunning ? "timer" : "stopwatch")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.orange)
                                    .lineLimit(1)
                                    .frame(width: timerFits ? 70 : max(40, centerWidth - 12))
                            }
                            .transition(.opacity)
                        } else {
                        MarqueeText(
                            .constant(showArtistInClosedNotch && !musicManager.artistName.isEmpty
                                      ? musicManager.songTitle + " · " + musicManager.artistName
                                      : musicManager.songTitle),
                            font: .system(size: 12, weight: .semibold),
                            nsFont: .subheadline,
                            textColor: Defaults[.playerColorTinting]
                                ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.7)
                                : .white,
                            minDuration: 2,
                            frameWidth: max(40, centerWidth - 12)
                        )
                        .frame(width: max(40, centerWidth - 12), height: 16)
                        .transition(.opacity)
                        }
                    }
                }
                .frame(
                    width: (coordinator.expandingView.show
                        && coordinator.expandingView.type == .music
                        && Defaults[.sneakPeekStyles] == .inline)
                        ? 380
                        : vm.closedNotchSize.width
                            + -cornerRadiusInsets.closed.top
                            + (showsCenterSongTitle ? closedNotchCenterExtra : 0)
                )

          HStack(spacing: 8) {
            if showsClosedSongTitle && showsClosedTimer {
                Label(timerManager.closedDisplayText, systemImage: timerManager.countdownRunning ? "timer" : "stopwatch")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .frame(width: closedNotchTitleWidth, alignment: .trailing)
                    .transition(.opacity)
            } else if showsClosedSongTitle {
                Text(showArtistInClosedNotch ? musicManager.artistName : "")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.gray)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: closedNotchTitleWidth, alignment: .trailing)
                    .transition(.opacity)
            }
            HStack {
                if useMusicVisualizer {
                    Rectangle()
                        .fill(
                            Defaults[.coloredSpectrogram]
                                ? Color(nsColor: musicManager.avgColor).gradient
                                : Color.gray.gradient
                        )
                        .frame(width: 50, alignment: .center)
                        .matchedGeometryEffect(id: "spectrum", in: albumArtNamespace)
                        .mask {
                            AudioSpectrumView(isPlaying: $musicManager.isPlaying)
                                .frame(width: 16, height: 12)
                        }
                } else {
                    LottieAnimationContainer()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(
                width: max(
                    0,
                    vm.effectiveClosedNotchHeight - 12
                        + gestureProgress / 2
                ),
                height: max(
                    0,
                    vm.effectiveClosedNotchHeight - 12
                ),
                alignment: .center
            )
          }
        }
        .frame(
            height: vm.effectiveClosedNotchHeight,
            alignment: .center
        )
    }

    @ViewBuilder
    var dragDetector: some View {
        if Defaults[.boringShelf] && vm.notchState == .closed {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $vm.dragDetectorTargeting) { providers in
            vm.dropEvent = true
            ShelfStateViewModel.shared.load(providers)
            return true
        }
        } else {
            EmptyView()
        }
    }

    private func doOpen() {
        withAnimation(animationSpring) {
            vm.open()
        }
    }

    // MARK: - Hover Management

    private func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch { return }
        hoverTask?.cancel()
        
        if hovering {
            withAnimation(animationSpring) {
                isHovering = true
            }
            
            if vm.notchState == .closed && Defaults[.enableHaptics] {
                haptics.toggle()
            }
            
            guard vm.notchState == .closed,
                  !coordinator.sneakPeek.show,
                  bannerCenter.current == nil,   // let the user click the banner
                  Defaults[.openNotchOnHover] else { return }
            
            hoverTask = Task {
                try? await Task.sleep(for: .seconds(Defaults[.minimumHoverDuration]))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    guard self.vm.notchState == .closed,
                          self.isHovering,
                          self.bannerCenter.current == nil,
                          !self.coordinator.sneakPeek.show else { return }
                    
                    self.doOpen()
                }
            }
        } else {
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    withAnimation(animationSpring) {
                        self.isHovering = false
                    }
                    
                    if self.vm.notchState == .open && !self.vm.isBatteryPopoverActive && !SharingStateManager.shared.preventNotchClose {
                        self.vm.close()
                    }
                }
            }
        }
    }

    // MARK: - Gesture Handling

    private func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .closed else { return }

        if phase == .ended {
            withAnimation(animationSpring) { gestureProgress = .zero }
            return
        }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20
        }

        if translation > Defaults[.gestureSensitivity] {
            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
            doOpen()
        }
    }

    private func handleUpGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .open && !vm.isHoveringCalendar else { return }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * -20
        }

        if phase == .ended {
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
        }

        if translation > Defaults[.gestureSensitivity] {
            withAnimation(animationSpring) {
                isHovering = false
            }
            if !SharingStateManager.shared.preventNotchClose { 
                gestureProgress = .zero
                vm.close()
            }

            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
        }
    }
}

struct FullScreenDropDelegate: DropDelegate {
    @Binding var isTargeted: Bool
    let onDrop: () -> Void

    func dropEntered(info _: DropInfo) {
        isTargeted = true
    }

    func dropExited(info _: DropInfo) {
        isTargeted = false
    }

    func performDrop(info _: DropInfo) -> Bool {
        isTargeted = false
        onDrop()
        return true
    }

}

struct GeneralDropTargetDelegate: DropDelegate {
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        return false
    }
}

#Preview {
    let vm = BoringViewModel()
    vm.open()
    return ContentView()
        .environmentObject(vm)
        .frame(width: vm.notchSize.width, height: vm.notchSize.height)
}
