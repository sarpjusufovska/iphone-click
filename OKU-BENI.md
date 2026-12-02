# EkMedia Click 3.0 — iOS (iPhone 7 Plus, iOS 15.x, jailbreak)

EkMedia Click 2.7'nin (Android) iOS'a taşınmış hâli. Dokunma, uzun basma, kaydırma ve yazı yazmayı
kaydeder, sonra aynı şekilde tekrar oynatır. Uygulama değil **tweak**'tir: SpringBoard içinde çalışır,
ekranda yüzen bir baloncuk olarak görünür, ana ekranda simgesi yoktur.

## Android → iOS karşılıkları

| Android (2.7)                                   | iOS (bu proje)                                                     |
|-------------------------------------------------|--------------------------------------------------------------------|
| AccessibilityService `dispatchGesture`          | SpringBoard içinden `IOHIDEvent` ile gerçek parmak olayı           |
| Kayıt katmanı (CaptureView) + passThrough       | SpringBoard'da güvenli `UIWindow`: yakalar → gizlenir → aynen iletir |
| AccessibilityNodeInfo ile öğe bulma (`find`)    | Uygulama ajanı `UIView` ağacında arar: kimlik → yazı → etiket → ipucu |
| Panodan yapıştır / `ACTION_SET_TEXT`            | Ajan: `UITextInput insertText:` (klavyeyle aynı yol), yedek: doğrudan yazma |
| `ACTION_IME_ENTER` (Gönder)                     | `textFieldShouldReturn` + `PrimaryActionTriggered` / çok satırda `"\n"` |
| Ekran görüntüsü + `ImageMatcher` (NCC)          | `_UICreateScreenUIImage` + aynı algoritma birebir                  |
| `TYPE_VIEW_TEXT_CHANGED` ile yazı kaydı          | `UITextField/UITextView TextDidChange` bildirimleri                |
| Ses tuşuyla durdur                              | Ses kısma tuşu (oynatma sürerken)                                  |
| `macros.json`, Yedekle / Geri yükle             | Aynı JSON biçimi; Android yedeği doğrudan içe aktarılır            |

```
 ┌──────────────── SpringBoard (EkMediaClickSB.dylib) ────────────────┐
 │ baloncuk + panel   kaydedici   oynatıcı   IOHID dokunma   görüntü   │
 └───────────────▲───────────────────────────┬─────────────────────────┘
   Darwin bildirimi + <uygulama kabı>/tmp/ekmc/*.json (sandbox'a takılmaz)
 ┌───────────────┴───────────── her uygulama (EkMediaClickApp.dylib) ───┐
 │ öğe bul (hit/find) · alana yaz (type) · Gönder (enter) · yazı kaydı  │
 └──────────────────────────────────────────────────────────────────────┘
```

## Gereksinimler

- iPhone 7 Plus, iOS 15.0 – 15.8.x
- **palera1n** jailbreak (A10 checkm8 cihazı). Varsayılan **rootless**; `palera1n -f` ile kurduysan **rootful** paketi kullan.
- ElleKit (palera1n ile gelir) — `mobilesubstrate` bağımlılığını karşılar
- Paket yöneticisi: Sileo veya Zebra; dosya için Filza önerilir

## Derleme

Theos klasör yolunda **boşluk sevmez** ("E k maide" gibi). Derlemeden önce projeyi boşluksuz bir yola kopyala.

### A) GitHub Actions (Windows'tan en kolayı)
1. GitHub'da **özel (private)** bir depo aç, bu klasörün içeriğini yükle.
2. **Actions** sekmesinde "Derle (.deb)" kendiliğinden çalışır (ya da *Run workflow*).
3. Bitince *Artifacts* → `EkMediaClick-debs` indir. İçinde iki paket var:
   - `..._iphoneos-arm64.deb` → **rootless** (palera1n varsayılan)
   - `..._iphoneos-arm.deb`   → **rootful** (`palera1n -f`)

### B) Mac veya Linux (Theos kurulu)
```sh
make package FINALPACKAGE=1                          # rootless
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=   # rootful
```

### C) Windows + WSL
`wsl --install` ile Ubuntu kur, içine Theos'u kur (`bash -c "$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)"`), sonra B'deki komutlar.

## Kurulum

1. `.deb` dosyasını telefona at (AirDrop, Filza, iCloud Drive…).
2. Filza'da dosyaya dokun → **Yükle**; ya da Sileo/Zebra'da yerel paket olarak aç.
   SSH ile: `dpkg -i EkMediaClick_*.deb && sbreload` (rootless'ta `/var/jb/usr/bin/dpkg`).
3. Respring. Birkaç saniye sonra ekranın sağında mavi **EK** baloncuğu çıkar.

## Kullanım

- **Baloncuğa dokun** → panel. Sürükle → yer değiştir (kenara yapışır).
- **Akıllı görev kaydı**: dokunduğun öğeyi kimliği/yazısı/etiketi ve çevresinin görüntüsüyle kaydeder;
  yazı alanlarına yazdıklarını ve klavyedeki Gönder/Return tuşunu adım olarak ekler.
  Oynatırken öğeyi ekranda arar (kaymış olsa bile bulur), bulamazsa görüntüyle arar.
- **Dokunma kaydı**: yalnızca ekran konumu; klavye tuşları da konumla kaydedilir.
- Kayıt sırasında ekran kenarı kırmızıdır; **bitirmek için baloncuğa dokun**, ad ver, kaydet.
- Kayda dokun → oynat. Sağdaki ⓘ → *Adımlar ve yazılar*, yeniden adlandır, sil.
- Yazı adımı → **Yazı ayarları**: her satır ayrı yazı, *Çoklu*, *Rastgele sıra*, *Kalp ekle* tikleri (Android ile aynı mantık).
- Oynatma sürerken baloncuk yeşil ve adım sayacını gösterir; **baloncuğa dokun** ya da **ses kısma tuşuna bas** → durur.
- Ayarlar: hız (0.25x–8x), tekrar (sonsuz dahil), turlar arası bekleme, öğe bekleme süresi, geri sayım,
  konumda uygulama kontrolü, insan gibi dokunma (±2 pt).
- **Günlük**: son çalıştırmanın adım adım kaydı (Android RunLog'un aynısı), kopyalanabilir.

### Yedek / Android'den aktarma
- Yedek dosyası: `/var/mobile/Documents/EkMediaClick-yedek.json` (Filza ile eriş).
- Android'de "Yedekle" ile aldığın dosyayı bu ada koyup panelde **Geri yükle** de.
  Android kayıtları ekran oranına göre ölçeklenip **konumla** oynatılır (Android paket adları/kimlikleri iOS'ta geçersizdir).
  Akıllı görevler için iOS'ta yeniden kayıt en sağlıklısıdır.
- Kayıtların asıl yeri: `/var/mobile/Library/EkMediaClick/macros.json`, ayarlar: `com.ekmedia.click` tercihleri.

## Android sürümünden farklar

- **Klavyeli yazma modu** (kayıttaki tuşlara tek tek basma) yok: yazılar her zaman doğrudan alana yazılır
  (Android'deki klavyesiz yolun karşılığı). Kayıttaki tuş konumları dosyada saklanır ama kullanılmaz.
- 2.4'teki kalıcı bildirim, simge gizleme, toast bastırma ve erişilebilirliği kendi açma iOS'ta gereksiz:
  tweak SpringBoard ile birlikte hep çalışır, ayrı bir uygulama simgesi yoktur.
- 2.5'teki 🎲 rastgele harf ve 2.7'deki 🔀 kelime karıştırma taşınmadı; eski kayıtlardaki bu bayraklar yok sayılır.
- Gecikme izleme (LagMonitor), öğe inceleyici (Inspector) ve hızlı oynat düğmesi yok.
- Ekran **dikey** varsayılır (iPhone 7 Plus ana ekranı yatay dönebilir; kayıt/oynatmayı dikeyde yap).
- Flutter, Unity/oyun motorları ve web sayfası içerikleri UIView ağacında öğe olarak görünmez:
  bu ekranlarda akıllı mod görüntüyle, o da olmazsa konumla çalışır.

## Sorun giderme

| Belirti | Neden / çözüm |
|---|---|
| Baloncuk çıkmıyor | Tweak yüklenmedi: ElleKit/palera1n doğru mu, doğru paket (rootless/rootful) mu? Respring. |
| "uygulama yanıt vermedi" | Ajan (`EkMediaClickApp`) o uygulamaya yüklenmedi; respring veya uygulamayı kapat-aç. Tweak devre dışı bırakıcılar (Choicy vb.) o uygulamayı engelliyor olabilir. |
| "dokunma motoru (IOHID) başlatılamadı" | Günlüğü ve sistem kaydını gönder (aşağıda). |
| Öğe bulunamıyor | Uygulama güncellenip ekranı değiştiyse yeniden kaydet; ya da *Öğe bekleme süresi*ni artır. |

Sistem kaydı: bilgisayarda `idevicesyslog | grep EkMediaClick` veya Mac'te Console.app'te `EkMediaClick` ara.

## Dosya yapısı

```
Makefile, control, .github/workflows/build.yml
Shared/EMCShared.h            ortak bildirim adları ve IPC dosyaları
EkMediaClickSB/               SpringBoard tweak'i
  Tweak.x                     giriş noktası, ses tuşu
  EMCModels.*                 Macro/Step/Target/TextVariant (Android JSON uyumlu), TextPicker
  EMCCore.*                   ayarlar, günlük, kayıt deposu, yedek
  EMCSystem.*                 IOHID dokunma, ekran görüntüsü + eşleştirme, IPC
  EMCEngine.*                 kaydedici ve oynatıcı
  EMCController.*             baloncuk, bildirim, yaşam döngüsü
  EMCPanel.*                  panel, adımlar, yazı ayarları, günlük ekranları
EkMediaClickApp/Agent.x       her uygulamaya yüklenen ajan
```
