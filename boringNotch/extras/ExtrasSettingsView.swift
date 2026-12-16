//
//  ExtrasSettingsView.swift
//  boringNotch (kişisel çatal)
//

import Defaults
import SwiftUI

struct ExtrasSettings: View {
    @Default(.showSongTitleInClosedNotch) var showSongTitle
    @Default(.closedNotchTitleWidth) var titleWidth
    @Default(.closedTitlePlacement) var placement
    @Default(.closedNotchCenterExtra) var centerExtra

    @Default(.weatherEnabled) var weatherEnabled
    @Default(.weatherCity) var weatherCity
    @Default(.weatherUnit) var weatherUnit
    @ObservedObject var weather = WeatherManager.shared

    @Default(.clipboardEnabled) var clipboardEnabled
    @Default(.clipboardLimit) var clipboardLimit

    @Default(.timerEnabled) var timerEnabled
    @Default(.notesEnabled) var notesEnabled

    @Default(.claudeEnabled) var claudeEnabled
    @Default(.claudePort) var claudePort
    @Default(.claudeBannerSeconds) var claudeBannerSeconds
    @ObservedObject var claude = ClaudeSessionsManager.shared

    @Default(.openNotchWidthMode) var widthMode
    @Default(.openNotchWidth) var customWidth
    @Default(.openNotchWidthWithCamera) var widthWithCamera
    @Default(.openNotchWidthNoCamera) var widthNoCamera

    private var mainScreenHasCamera: Bool { (NSScreen.main?.safeAreaInsets.top ?? 0) > 0 }

    private func widthSlider(_ title: String, _ value: Binding<CGFloat>) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: 440...maxOpenNotchWidth, step: 10)
            Text("\(Int(value.wrappedValue)) pt").foregroundStyle(.secondary).frame(width: 50)
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("Genişlik", selection: $widthMode) {
                    ForEach(OpenNotchWidthMode.allCases) { Text($0.rawValue).tag($0) }
                }
                if widthMode == .automatic {
                    widthSlider("Kamera çentikli ekran", $widthWithCamera)
                    widthSlider("Çentiksiz ekran", $widthNoCamera)
                } else {
                    widthSlider("Açık çentik", $customWidth)
                }
            } header: {
                Text("Açık çentik boyutu")
            } footer: {
                Text("Bu ekran: \(mainScreenHasCamera ? "kamera çentikli (MacBook)" : "çentiksiz (harici monitör)"). Genişlik tüm sekmelerde aynı kalır; değişiklik çentik bir sonraki açılışında uygulanır.")
            }

            Section {
                Defaults.Toggle(key: .showSongTitleInClosedNotch) {
                    Text("Kapalı çentikte şarkı adını göster")
                }
                Picker("Yerleşim", selection: $placement) {
                    ForEach(ClosedTitlePlacement.allCases) { Text($0.rawValue).tag($0) }
                }
                .disabled(!showSongTitle)
                Defaults.Toggle(key: .showArtistInClosedNotch) {
                    Text("Sanatçıyı da göster")
                }
                .disabled(!showSongTitle)
                HStack {
                    Text("Yan alan genişliği")
                    Slider(value: $titleWidth, in: 60...220, step: 10)
                    Text("\(Int(titleWidth)) pt").foregroundStyle(.secondary).frame(width: 50)
                }
                .disabled(!showSongTitle || placement == .center)
                HStack {
                    Text("Orta alanı genişlet")
                    Slider(value: $centerExtra, in: 0...240, step: 10)
                    Text("+\(Int(centerExtra)) pt").foregroundStyle(.secondary).frame(width: 50)
                }
                .disabled(!showSongTitle || placement == .sides)
            } header: {
                Text("Müzik")
            } footer: {
                Text("Otomatik: kamera çentiği olan ekranda (MacBook) ad çentiğin yanlarına taşar; çentiksiz ekranda (Mac mini + monitör) ortadaki alanda gösterilir, sığmazsa kayar.")
            }

            Section {
                Defaults.Toggle(key: .weatherEnabled) { Text("Hava durumunu göster") }
                TextField("Şehir", text: $weatherCity)
                    .disabled(!weatherEnabled)
                Picker("Birim", selection: $weatherUnit) {
                    ForEach(TemperatureUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                .disabled(!weatherEnabled)
                Defaults.Toggle(key: .weatherInHeader) { Text("Üst çubukta sıcaklık") }
                    .disabled(!weatherEnabled)
                Defaults.Toggle(key: .weatherInHome) { Text("Ana sekmede hava kartı") }
                    .disabled(!weatherEnabled)
                HStack {
                    if let err = weather.errorText {
                        Text(err).foregroundStyle(.red)
                    } else if let t = weather.temperature {
                        Text("\(weather.cityName): \(Int(t.rounded()))° \(weather.conditionText)")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Yenile") { Task { await weather.refresh() } }
                }
            } header: {
                Text("Hava durumu")
            } footer: {
                Text("Veri: Open-Meteo (anahtar gerekmez), 30 dakikada bir yenilenir.")
            }

            Section {
                Defaults.Toggle(key: .clipboardEnabled) { Text("Pano geçmişi sekmesi") }
                Stepper(value: $clipboardLimit, in: 5...200, step: 5) {
                    HStack {
                        Text("Saklanacak öğe")
                        Spacer()
                        Text("\(clipboardLimit)").foregroundStyle(.secondary)
                    }
                }
                .disabled(!clipboardEnabled)
            } header: {
                Text("Pano geçmişi")
            } footer: {
                Text("Geçmiş yalnız bellekte tutulur, diske yazılmaz. Parola yöneticilerinin gizli işaretlediği kopyalar kaydedilmez.")
            }

            Section {
                Defaults.Toggle(key: .timerEnabled) { Text("Zamanlayıcı sekmesi (geri sayım + kronometre)") }
                Defaults.Toggle(key: .timerShowInClosedNotch) { Text("Çalışan zamanlayıcıyı kapalı çentikte göster") }
                    .disabled(!timerEnabled)
                Defaults.Toggle(key: .notesEnabled) { Text("Hızlı not sekmesi") }
            } header: {
                Text("Araçlar")
            }

            Section {
                Defaults.Toggle(key: .claudeEnabled) { Text("Claude Code bildirimleri") }
                Defaults.Toggle(key: .claudeNotifyPermission) { Text("İzin isteklerini bildir") }
                    .disabled(!claudeEnabled)
                Defaults.Toggle(key: .claudeNotifyDone) { Text("Biten işleri bildir") }
                    .disabled(!claudeEnabled)
                Defaults.Toggle(key: .claudeNotifyIdle) { Text("Yanıt bekleyen oturumları bildir") }
                    .disabled(!claudeEnabled)
                Defaults.Toggle(key: .claudeSound) { Text("Sesli uyarı") }
                    .disabled(!claudeEnabled)
                HStack {
                    Text("Şerit süresi")
                    Slider(value: $claudeBannerSeconds, in: 3...20, step: 1)
                    Text("\(Int(claudeBannerSeconds)) sn").foregroundStyle(.secondary).frame(width: 44)
                }
                .disabled(!claudeEnabled)
                HStack {
                    Text("Port")
                    Spacer()
                    TextField("", value: $claudePort, format: .number.grouping(.never))
                        .frame(width: 80)
                        .multilineTextAlignment(.trailing)
                }
                .disabled(!claudeEnabled)
                HStack(spacing: 6) {
                    Circle().fill(claude.listening ? .green : .red).frame(width: 8, height: 8)
                    Text(claude.listening
                         ? "127.0.0.1:\(claudePort) dinleniyor · \(claude.sessions.count) oturum"
                         : (claude.listenerError ?? "Kapalı"))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Claude")
            } footer: {
                Text("Her Claude Code yapılandırmasına (~/.claude, ~/.claude-is) `notch-claude-hook` hook'u eklenir; tüm oturumlar session_id ile ayrı izlenir. İzin istekleri çözülene kadar daha uzun görünür. Port değişirse hook'taki BORING_NOTCH_PORT da değişmeli.")
            }
        }
        .navigationTitle("Eklentiler")
    }
}
