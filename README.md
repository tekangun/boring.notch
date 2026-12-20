# Boring Notch: kişisel çatal (tekangun)

> **Resmî sürüm değildir.** Bu depo, [TheBoredTeam/boring.notch](https://github.com/TheBoredTeam/boring.notch) projesinin kişisel bir çatalıdır ve orijinal ekiple bağlantısı yoktur. Orijinal proje ve tüm temel özellikleri onlara aittir; buradaki eklemeler 2.7.3 sürümünün üzerine yapılmıştır. Orijinal README: [README.upstream.md](README.upstream.md).
>
> *Unofficial personal fork of Boring Notch 2.7.3 with extras: persistent song title in the closed notch, smart media source, notification inbox (Claude Code, WhatsApp/Telegram/Mail badges, Notification Center), weather, clipboard history, timer, quick note, auto-hide. UI follows the system language (English / Turkish). GPL-3.0, like upstream.*

![Ana sayfa](docs/screenshots/home.png)

## Neler eklendi?

### Kapalı çentik
![Kapalı çentik](docs/screenshots/closed.png)

- **Şarkı adı sürekli görünür.** Müzik çalarken albüm kapağının yanında şarkı adı (isteğe bağlı sanatçı) durur.
  - Kamera çentiği olan MacBook'ta yazı çentiğin yanına, çentiksiz ekranda (Mac mini, harici monitör) ortaya kayan yazı olarak yerleşir. Ekran otomatik algılanır, Ayarlar'dan elle de seçilebilir.
- **Okunmamış bildirim sayısı** sağda kırmızı rozet olarak görünür. Müzik kartı yerinden kaymaz; çentik yalnız sağa doğru büyür.
- **Zamanlayıcı:** Çalışan zamanlayıcı sığıyorsa şarkının yanında, sığmıyorsa şarkıyla dönüşümlü kart olarak gösterilir.
- **Birden fazla medya:** Çalan başka medya (ör. tarayıcıdaki video) varsa ana müziğin altından kayan kartlarla sırayla gösterilir.
- **Anlık şeritler:** Claude, zamanlayıcı ve uygulama bildirimleri çentikte kısa bir şerit olarak çıkar. Tıklayınca ilgili uygulama açılır.
- **Boştayken soluklaşma:** Müzik, zamanlayıcı ya da bildirim yokken çentik soluklaşır (varsayılan) ya da tamamen gizlenir.

### Akıllı medya kaynağı
- Yeni **Smart** kaynağı Spotify ve Apple Music'i tarayıcıdaki medyanın önüne koyar. Tarayıcıdaki video kapanınca arkadaki Spotify kaybolmaz.
- Boştayken ▶︎ düğmesi seçilen uygulamayı açar ve çalmaya başlatır (Spotify kuruluysa varsayılan Spotify).

### Ana sayfa
Müzik, hava durumu ve takvim tek satırda. Sütun genişlikleri çentik genişliğine göre hesaplanır, hiçbiri kesilmez.

### Bildirimler
![Bildirimler](docs/screenshots/inbox.png)

- Kaynağa göre gruplanır: Claude, zamanlayıcı, uygulamalar.
- WhatsApp, Telegram, Mail ve Mesajlar'daki okunmamış sayıları Dock rozetlerinden okunur. İstenirse tüm uygulamalar izlenir.
- Bildirim Merkezi'ne düşen şeritler de yakalanabilir.
- Bir satıra tıklayınca ilgili uygulama açılır.
- Başka yerde okunanlar anlık düşer: Claude oturumuna yazınca, uygulamaya geçince ya da Dock rozeti azalınca (ör. maili telefondan okuyunca) o bildirimler okundu sayılır.
- Bunlar için Erişilebilirlik izni gerekir; okuma imzasız XPC yardımcısında yapılır.

### Claude Code
![Claude oturumları](docs/screenshots/claude.png)

- Claude Code oturumlarının **izin istekleri**, **giriş beklemeleri** ve **biten işleri** anlık bildirim olarak gelir.
- Birden fazla oturum ve birden fazla Claude yapılandırması (ör. kişisel `~/.claude`, iş `~/.claude-is`) ayrı ayrı izlenir; iş oturumları “İş” etiketi taşır.
- Uygulama yalnız `127.0.0.1:48765` adresini dinler. Hook betiği olayı oraya gönderir; izin istekleri dışında Claude'u hiçbir zaman engellemez.
- **İzin isteklerini çentikten yanıtlama:** izin isteğinde çentikte **İzin ver / Reddet** düğmeleri çıkar (şeritte ve açık çentikteki oturum satırında). Hook en fazla 45 saniye bekler (`NOTCH_PERMISSION_WAIT` ile değişir). Uygulama kapalıysa, süre dolarsa ya da terminalden yanıtlarsanız Claude kendi izin sorusuyla normal devam eder. Ayarlar > Ekstralar'dan kapatılabilir.
- Dinleyici yalnız uygulamanın ürettiği anahtarı (`X-Notch-Token`) taşıyan istekleri kabul eder; tarayıcıdan gelen istekler (Origin/Sec-Fetch başlıkları, yerel olmayan Host, JSON olmayan gövde) reddedilir. Hook betikleri anahtarı her olayda `defaults read theboringteam.boringnotch claudeHookToken` ile okur. Eski hook betikleri anahtar göndermediği için kurulum betiklerini yeniden çalıştırın. Elle test: `curl -H "X-Notch-Token: $(defaults read theboringteam.boringnotch claudeHookToken)" http://127.0.0.1:48765/status`

### Araçlar
| Pano geçmişi | Zamanlayıcı | Hızlı not |
|---|---|---|
| ![Pano](docs/screenshots/clipboard.png) | ![Zamanlayıcı](docs/screenshots/timer.png) | ![Not](docs/screenshots/notes.png) |

- **Pano geçmişi:** Yalnız bellekte tutulur; parola yöneticilerinin gizli/geçici kopyaları atlanır.
- **Zamanlayıcı:** Geri sayım ve kronometre (tur zamanlarıyla).
- **Hızlı not:** Otomatik kaydedilir.

### Hava durumu
- Konumdan (CoreLocation) ya da Ayarlar'dan aranıp seçilen şehirden alınır. Veri kaynağı: [Open-Meteo](https://open-meteo.com), anahtar gerekmez.
- Başlıkta küçük bir gösterge, ana sayfada saatlik tahminli bir kart olarak görünür.

### Diğer
- **Açık çentik genişliği:** Sekmeler arasında değişmez. Kamera çentiği olan ve olmayan ekran için ayrı otomatik değer var, elle de ayarlanabilir.
- **Dil:** Yeni ayarlar ve içerik sistem diline göre İngilizce ya da Türkçe.
- **Ayarlar > Eklentiler:** Hepsi buradan açılıp kapatılır.
- **İzinler:** Gerekenler (Konum, Erişilebilirlik) ilk açılışta istenir.
- **Güncelleme kapalı:** Sparkle otomatik güncellemesi kapatıldı, orijinal sürüm bu çatalın üzerine yazılmasın diye.

## Kurulum

### Hazır sürüm
1. [Releases](https://github.com/tekangun/boring.notch/releases) sayfasından `Boring-Notch-*.zip` dosyasını indirip açın, `Boring Notch.app`'i **Uygulamalar** klasörüne taşıyın.
2. Homebrew ile kurulmuş orijinal sürüm varsa önce onu kaldırın, ikisi aynı yeri ve aynı uygulama kimliğini kullanır:
   ```sh
   brew uninstall --cask boring-notch
   ```
3. Uygulama Apple tarafından imzalanmadığı için ilk açılışta macOS uyarı verir. İki yoldan biri:
   - Açmayı deneyin, sonra **Sistem Ayarları › Gizlilik ve Güvenlik**'te en alttaki **Yine de Aç**'a basın; ya da
   - Terminal'de:
     ```sh
     xattr -dr com.apple.quarantine "/Applications/Boring Notch.app"
     ```
4. İlk açılışta Konum (hava durumu) ve Erişilebilirlik (uygulama bildirimleri) izinlerini verin. Müzik ve takvim izinleri orijinal uygulamadaki gibi istenir.

Gereksinim: macOS 14 veya üstü, Apple Silicon (M1 ve sonrası). Kamera çentikli tüm MacBook'lar Apple Silicon'dır.

### Claude Code bildirimleri (isteğe bağlı)
```sh
git clone https://github.com/tekangun/boring.notch.git
cd boring.notch
./scripts/install-claude-hook.sh                # ~/.claude (ve varsa ~/.claude-is)
./scripts/install-claude-hook.sh ~/.baska-claude  # ya da istediğiniz yapılandırmalar
```
Betik:
- `notch-claude-hook`'u `~/Developer/bin` (varsa) ya da `~/.local/bin` altına kopyalar.
- `settings.json` dosyasına hook'ları ekler. Var olan hook'lara dokunmaz, önce yedek alır, tekrar çalıştırmak güvenlidir.
- İzin isteği hook'unun süresini 60 saniyeye çıkarır (eski kurulumlarda betiği bir kez daha çalıştırın).

Hook'lar yeni açılan Claude Code oturumlarında devreye girer.

### Kaynaktan derleme
Xcode 16 veya üstü gerekir.
```sh
./scripts/build-install.sh
```
Betik:
- Release derler.
- Anahtar zincirinde `Boring Notch Local Signing` adlı kendinden imzalı bir sertifika varsa onunla, yoksa ad-hoc imzalar. Sabit bir imza, derlemeler arasında Erişilebilirlik ve Konum izinlerinin korunmasını sağlar.
- Uygulamayı `/Applications`'a kurup başlatır.

## Teknik notlar
- Yeni kodun neredeyse tamamı `boringNotch/extras/` altında (Xcode senkron klasörü).
- Orijinal dosyalara dokunulan yerler:
  - `ContentView`: kapalı çentik
  - `NotchHomeView`: ana sayfa düzeni
  - `TabSelectionView` ve `BoringHeader`: sekmeler, hava göstergesi
  - `matters.swift`: boyutlar
  - `MusicManager` ve `Constants`: Smart kaynağı
  - XPC yardımcısı: `AccessibilityReaders.swift`
- Türkçe çeviriler `scripts/tr-strings.json` dosyasında; `python3 scripts/merge-tr-strings.py` ile `Localizable.xcstrings`'e eklenir.

## Lisans
Orijinal proje gibi [GPL-3.0](LICENSE). Üçüncü taraf lisansları: [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES). “Boring Notch” adı ve simgesi orijinal ekibe aittir.
