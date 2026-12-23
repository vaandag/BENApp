# BENApp

BENApp; insanları, yerleri, zamanları ve anıları bir araya getiren Flutter tabanlı sosyal anı uygulamasıdır.

## Ürün omurgası

- Ana navigasyon: **BEN | Harita | + | Mesajlar | Profil**
- Görsel dil: tek tutarlı koyu/turkuaz BEN teması; tam açık tema tüm ekranlar için ayrı tasarım ve kabul testi gerektirir.
- BEN akışı: herkese açık anıların keşfi.
- Bağlar: takip edilen hesapların paylaşımları.
- Story ve kalıcı anı birbirinden ayrı içerik türleridir.
- BEN World: MapLibre tabanlı 3D şehir/harita deneyimi ve konumlu anı keşfi.
- Anı Ağacı, profil, rozetler, yorumlar, beğeniler, kaydetme ve bildirimler.
- Birebir mesajlaşma, bildirimler ve bölgesel topluluk iletişimi. Canlı yayın V1 sonrasına ertelenmiştir.

## Teknoloji

- Flutter / Dart istemcisi.
- PHP REST API, PDO ve SQLite şema/migrasyon katmanı.
- Merkezi ağ istemcisi: `lib/core/network/api_client.dart`.
- Kimlik doğrulama token'ı Bearer başlığıyla API isteklerine eklenir.
- Özel medya erişimi `/api/media/{filename}` üzerinden yetkilendirilir.
- 3D harita ekranı `maplibre_gl` ve OpenFreeMap stilini kullanır.

## Yerel geliştirme

Flutter bağımlılıklarını yükle:

```bash
flutter pub get
flutter analyze
flutter test
```

PHP kontrollerini çalıştır (PHP 8.3 ve PDO SQLite gerekir):

```bash
find backend -type f -name '*.php' -print0 | xargs -0 -n1 php -l
php backend/tests/schema_migration_test.php
php backend/tests/account_deletion_test.php
php backend/tests/notifications_test.php
php backend/tests/messaging_test.php
php backend/tests/live_chat_test.php
php backend/tests/live_sessions_test.php
php backend/tests/live_ice_config_test.php
php backend/tests/social_search_test.php
php backend/tests/social_profile_privacy_test.php
```

Android emülatöründe yerel API kullanımı:

```bash
flutter run --dart-define=BEN_API_URL=http://10.0.2.2:8080/api
```

Fiziksel cihazda bilgisayarın yerel ağ IP adresini kullan. Üretim derlemesinde API kökü HTTPS olmalı ve `/api` ile bitmelidir.

## Sesli anı medya desteği

- Flutter istemcisi MP3, M4A, AAC, WAV, OGG ve FLAC dosyalarını seçip uygulama belgelerine kopyalar.
- Ses anıları hesap kapsamlı yerel taslak/senkronizasyon akışına girer ve medya yüklemesi aynı idempotent korumalı upload uç noktasını kullanır.
- Backend ses MIME imzasını doğrular ve yüklemeyi 25 MB ile sınırlar.
- Anı detay ekranı korumalı medya URL'sini kimlik doğrulama başlıklarıyla açar; oynat/duraklat ve zaman çizgisi kontrollerini sunar.
- Uçtan uca kod yolu mevcuttur; iOS ve Android cihazlarında dosya seçme, yükleme/yeniden deneme ve oynatma kabul testleri yayın öncesi tamamlanmalıdır.

## Canlı yayın ICE/TURN yapılandırması

Canlı yayın uç noktası her oturumda STUN adreslerini sunar. Üretimde farklı mobil/Wi-Fi ağları arasında medya aktarımını güçlendirmek için erişilebilir bir coturn uyumlu TURN servisi yapılandırılmalıdır:

- `BEN_TURN_URLS`: virgülle ayrılmış `turn:`/`turns:` adresleri; ör. `turn:turn.example.com:3478?transport=udp,turns:turn.example.com:5349?transport=tcp`.
- `BEN_TURN_SHARED_SECRET`: coturn REST API ile aynı paylaşılan anahtar; yalnızca PHP sunucusunda tutulur.
- API, bir saat geçerli ve oturum açmış kullanıcıya özel TURN kimlik bilgilerini üretir. Gizli anahtar istemciye gönderilmez.
- Değerler yoksa istemci STUN ile denemeye devam eder; bazı NAT/operatör ağlarında bu bağlantı için yeterli olmayabilir.

Yayın öncesi yayıncı ve izleyiciyi farklı ağlardaki iki fiziksel cihazda test et. CI'daki ICE testi yapılandırma ve imza üretimini doğrular; gerçek UDP/TCP relay erişimini doğrulamaz.

## CI ve iOS testi

`.github/workflows/ios.yml` iş akışı PHP testleri, Flutter analiz/test, Android debug APK ve iOS imzasız IPA üretimini kapsar. iOS IPA, SideStore gibi yan yükleme akışlarıyla cihaz testi içindir; App Store dağıtım paketi değildir.

Workflow PHP kaynaklarını üretim hosting hesabına dağıtmaz. Backend güncellemesi için hosting sağlayıcısına uygun ayrı ve güvenli bir dağıtım süreci gerekir. `BEN_API_URL` ve `BEN_MAPTILER_KEY` gibi değerler GitHub Actions secrets veya workflow girdileri üzerinden sağlanır; gizli anahtarlar kaynak koda yazılmamalıdır.

## V1 ürün kapsamı

Canlı yayın, canlı hediyeler ve yayıncı kazançları ilk sürüm kapsamı dışındadır. Ana ürün odağı BEN WORLD, konumlu anılar, Stories, sosyal bağlantılar, mesajlaşma ve yer keşfidir. Ayrıntı: [BEN V1 ürün kapsamı](docs/BEN_V1_PRODUCT_SCOPE.md).

## Denetim

Güncel ürün/mimari envanteri, riskler ve yayın öncesi kabul listesi için [BENAPP_PLATFORM_AUDIT_2026-12-14.md](BENAPP_PLATFORM_AUDIT_2026-12-14.md) dosyasına bakın. Önceki `BENAPP_AUDIT_V214.md` belge geçmişi olarak korunur.

## Ürün koruma kuralları

- `main` dalı için açık onay olmadan değişiklik yapma.
- 3D MapLibre deneyimini 2D haritayla değiştirme.
- Ana navigasyonu, harita pinlerini, turkuaz/koyu temayı ve mevcut anı akışlarını koru.
- Üretim sunucusunda doğrulanmamış bir özelliği çalışıyor olarak işaretleme.
