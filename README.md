<p align="center">
  <img src="Assets/logo.png" width="160" alt="Ada logosu">
</p>

<h1 align="center">Ada</h1>

<p align="center">
  MacBook notch'u için Dynamic Island — müzik, zamanlayıcı, bildirimler ve bir sürü widget.<br>
  <a href="https://github.com/aliapaydin/Ada/releases/latest"><b>⬇️ Son sürümü indir</b></a>
</p>

---

Fareyi notch'a götür, ada yaylanarak açılsın. Kapalıyken bile çalan şarkının kapağını,
ekolayzeri ya da geri sayımı notch'un iki yanında gösterir.

## Özellikler

- **🎵 Medya:** Spotify, Apple Music ve tarayıcıdaki Spotify Web / YouTube / YouTube Music / SoundCloud. Kapaktan renk alan arka plan parlaması, akıcı ilerleme çubuğu.
- **⏱ Zamanlayıcı sekmesi:** Zamanlayıcı, turlu kronometre, Odak (Pomodoro) ve gün sayan Geri sayım.
- **🌅 Canlı ana sayfa:** Arka plan günün saatine (gün doğumu/batımı) ve hava durumuna göre değişir: yıldızlar, kayan yıldız, güneş ışınları, bulut, yağmur, kar, sis, şimşek.
- **📸 Ekran görüntüsü:** Başlıktaki butonla bölge seç; masaüstüne, panoya ve rafa.
- **📥 Bildirimler:** Yerel ağdan HTTP ile bildirim gönder (Raspberry Pi, script'ler, CI…); zamanlayıcı, odak ve su hatırlatmaları da buraya düşer.
- **🧩 Widget kütüphanesi:** Saat, hava durumu, ay takvimi, etkinlikler, pil, sistem, hızlı not, pano geçmişi, dosya rafı, ayna, döviz ve altın, dünya saatleri, METAR, ağ hızı, su takibi, uygulama başlatıcı, günün sözü, GitHub katkıları, sıradaki toplantı (tek tıkla katıl), renk seçici, kestirmeler, tepemdeki uçaklar (radar), gökyüzü (ay evresi, gün doğumu/batımı), cihaz pilleri, haber başlıkları.
- **✋ Düzenleme modu:** Ayarlar açıkken widget'lar titrer; sürükleyip sırala, ➖ ile kaldır.
- **🌗 Açık / koyu tema**, üç animasyon stili, kapak rengine göre vurgu.
- **🔄 Otomatik güncelleme:** Yeni sürüm çıkınca kendini günceller.


## ⚡️ Sistem canlı aktiviteleri

Şarj takılınca dolan pil, pil azalınca uyarı, AirPods / Bluetooth kulaklık bağlanınca simgesi, internet gidip gelince Wi‑Fi simgesi, notch'un iki yanında birkaç saniye görünür. İndirmeler notch'u genişletmez: adayı açınca İndirilenler sekmesinde süren indirmeler (ilerleme, hız, kalan süre) ve son inen dosyalar görünür. Müzik artık notch'u genişletmez (macOS'un kendi göstergesi yeter).

## ⏳ Geri sayımlar

Zamanlayıcı › Geri sayım sekmesinde "+" kartıyla adadan çıkmadan yeni geri sayım eklenir: isim, simge, gün / ay / saat / dakika. Bir günden az kalınca saniye saniye sayar.

## 🦀 Yengeç

Ada'nın maskotu, notch'un yanında oturan tek bir yengeç. Sabahları günaydın deyip kahvesini içer, öğleden sonra çay ister misin diye sorar, cuma akşamı hafta sonunu kutlar, espri yapar. Kopyaladığın şeyi eline kâğıt alıp okuyup yorumlar (şifreye benzeyenlere bakmaz), hangi uygulamada çalıştığını fark eder, çalan şarkı hakkında fikrini söyler. Menü çubuğunda sağa doğru gezinir, aşağı sarkıp klavyeye uzanır, bazen düşüp başı döner. Durmadan kıpırdanır: etrafa bakar, kabuğunu parlatır, esner, sıkılır, coşar. Ada açılınca içinde gezinir, arada adaya saklanır: aç ve gözlerini bul 🙈.

## Kurulum

1. [Releases](https://github.com/aliapaydin/Ada/releases/latest) sayfasından `Ada.zip`'i indir, aç ve `Ada.app`'i **Uygulamalar** klasörüne taşı.
2. Ada henüz Apple tarafından onaylı (notarize) değil. İlk açılışta macOS uyarı verirse:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Ada.app
   ```
   ya da **Sistem Ayarları › Gizlilik ve Güvenlik › "Yine de Aç"**.
3. Sonraki sürümler otomatik gelir (Ayarlar › Hakkında).

**Gereksinim:** macOS 14 Sonoma veya üstü, notch'lu bir MacBook (notch'suz ekranlarda da çalışır).

## İzinler

| Ne için | Nerede |
|---|---|
| Spotify / Music / tarayıcıyı okumak | İlk seferde "Ada, X'i denetlemek istiyor" → İzin ver |
| Tarayıcı sekmeleri | Chrome: Görünüm › Geliştirici › "Apple Events'ten JavaScript'e izin ver" |
| Ayna widget'ı | Kamera |
| Takvim widget'ları | Takvimler |

## Kaynaktan derleme

```bash
git clone https://github.com/aliapaydin/Ada.git
cd Ada
./build-app.sh
open build/Ada.app
```
Xcode gerekir (SwiftUI makroları Command Line Tools'ta yok).

## Yeni sürüm yayınlama

```bash
./release.sh 0.6 "Yeni widget'lar"
```
Bu komut sürüm numarasını yazar, commit'ler, `v0.6` etiketini gönderir. GitHub Actions
uygulamayı derleyip `Ada.zip` ile bir Release oluşturur; kullanıcılardaki Ada birkaç saat
içinde (ya da Ayarlar › Hakkında › Denetle ile hemen) kendini günceller.

## Bildirim gönderme (HTTP)

```bash
curl -d "Build bitti ✅" http://MacBook-Air.local:7777

curl -X POST http://MacBook-Air.local:7777 \
  -H "Content-Type: application/json" \
  -d '{"title":"Yeni mail","body":"Haftalık rapor geldi","app":"Outlook agent","icon":"envelope.fill"}'
```
Python örneği: `examples/ada_notify.py`. Port ve token Ayarlar › Bildirimler'de.

## Teşekkürler

Open-Meteo · Frankfurter (ECB) · xaus.com · aviationweather.gov · OpenSky Network · github-contributions-api

## Lisans

MIT © Ali Apaydın
