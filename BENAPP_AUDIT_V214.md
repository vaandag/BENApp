# BENApp V214 — Kaynak Kodu Denetimi

Tarih: 2026-12-04  
Denetlenen dal: `ui/ben-design-system-v1`  
Denetim tabanı: `7dff366ee4ce4694501f3842b774251de35c5134`

## Kapsam ve yöntem

Bu turda Git ağacı (338 dosya) ve aşağıdaki ana alanlar kaynak kodu üzerinden incelendi: Flutter uygulama kabuğu ve navigasyon, ana akış/story, 3D MapLibre haritası, anı oluşturma/model/medya servisleri, API istemcisi, kimlik doğrulama, profil, mesaj ekranı, PHP yönlendiricisi, şema/migrasyonlar, auth/messaging/notification/live-chat/live-session modülleri, PHP testleri ve iOS/Android CI iş akışı.

Bu bir kaynak kodu denetimidir; üretim sunucusuna dağıtım, gerçek hesaplarla cihaz testi, yük testi, penetrasyon testi veya tüm özellikler için uçtan uca kabul testi yapılmış değildir.

## Doğrulanmış olumlu bulgular

- API çağrıları merkezi `ApiClient` üzerinden yapılıyor; Bearer token başlıkları ve medya URL çözümleme desteği bulunuyor.
- Mesaj ekranı `messages/conversations`, `messages`, `messages/read` ve mesaj düzenleme/silme uçlarını çağırıyor; artık bu ekranı yalnızca demo/local sohbet olarak tanımlamak doğru değil.
- PHP şeması canlı oturum eşleri, sinyalleşme, canlı sohbet, hediyeler, bildirim cihazları, engelleme ve şikâyet tablolarını içeriyor.
- PHP testleri medya MIME/gizlilik, şema migrasyonu, sahiplik, hesap silme, admin erişimi, mesajlaşma, yorum etkileşimleri, duyurular, canlı oturum temizliği, canlı sohbet, okunmamış bildirim ve coin işlemlerini kapsıyor.
- V214 CI çalışmasında (run 47263073892) PHP test adımları, Flutter Analyze ve Flutter Tests başarılı. Android debug APK adımı denetim anında sürüyordu; IPA henüz doğrulanmış değil.

## Bulgular ve öncelikler

### P1 — Müzik anısı uçtan uca tamamlanmamış

- `main_screen.dart` müzik seçeneğinde kullanıcıya “ses dosyası seçimi yakında eklenecek” mesajı gösteriyor.
- `create_memory_screen.dart` yalnızca text/photo/video/location türlerini tanımlıyor.
- Bu nedenle müzik anısı için gerçek dosya seçimi, yükleme, sunucu saklama, model eşlemesi ve oynatma akışı mevcut kaynakta tamamlanmış değil.
- Öneri: ayrı bir özellik çalışması olarak audio picker, MIME/uzantı doğrulaması, güvenli upload, model/repository desteği, oynatıcı kontrolleri ve testleri birlikte uygulanmalı. Sadece UI butonu eklenmemeli.

### P1 — Üretim backend dağıtımı CI'dan bağımsız

- `.github/workflows/ios.yml` PHP testlerini çalıştırıyor ve Android/iOS artefaktları üretiyor.
- Workflow'da PHP backend dosyalarını `api.bicanem.store` sunucusuna dağıtan bir deploy adımı görünmüyor.
- GitHub'a PHP değişikliği göndermek tek başına üretim API'sini güncellemez.
- Öneri: hosting sağlayıcısının desteklediği güvenli deploy yöntemi ve secret'lar netleştirilmeden otomatik backend deploy varsayılmamalı.

### P2 — README mimari bilgisi güncel değil

- README, OpenStreetMap/2D harita ve bazı eski API/yerel çalışma davranışlarını temel mimari olarak anlatıyor.
- Aktif BEN World ekranı MapLibre kullanıyor; ürün kararı 3D haritanın ana ve tek deneyim olması.
- Öneri: README, gerçek ekran/servis mimarisi, backend dağıtım sınırı, test komutları ve iOS SideStore artefaktıyla uyumlu hale getirilmeli.

### P2 — Canlı yayın gerçek cihaz/çoklu kullanıcı testi gerekli

- Kaynakta WebRTC, peer heartbeat, signaling, canlı sohbet ve oturum temizleme parçaları mevcut.
- CI davranış testleri PHP katmanını kapsıyor; bunlar iOS/Android cihazlar arasında kamera/mikrofon izinleri, ağ değişimi, ICE bağlantısı, arka plana geçiş ve eş zamanlı izleyici davranışını kanıtlamaz.
- Öneri: iki gerçek cihazla host/viewer test senaryosu ve bağlantı kesilmesi/yeniden bağlanma doğrulaması.

### P2 — Bildirimlerin hedef içeriğe yönlendirilmesi doğrulanmalı

- Bildirim listesi ve detay ekranları mevcut.
- Bildirim türü/target kimliğinin her bildirim kaynağında doğru doldurulduğu ve tıklamanın ilgili gönderi/yorum/kullanıcıya açıldığı uçtan uca testlerle doğrulanmalı.
- Öneri: her bildirim türü için backend fixture + Flutter navigation testi.

### P3 — Profil etkileşimlerinin kullanıcı beklentisine göre gözden geçirilmesi

- Profilde anı, anı grubu, rozet ve harita kartları için ayrı tıklama davranışları bulunuyor.
- Bazı istatistik alanları salt gösterim; etkileşimli oldukları varsayılmamalı.
- Öneri: profil kartları için tekil kabul kriterleri belirlenip doğrudan hedef içeriğe navigasyon testleri eklenmeli.

## Sonraki güvenli çalışma sırası

1. README ve mimari dokümantasyonunu güncelle.
2. Müzik anısı özelliğini uçtan uca tasarla ve uygula.
3. Bildirim hedef yönlendirmelerini test et.
4. Mesajlaşma ve canlı yayın için çok kullanıcılı kabul testleri ekle.
5. 3D harita pinleri, fotoğraf/video önizlemeleri ve konum güncellemeleri için widget/integration testlerini genişlet.
6. Üretim backend dağıtım sürecini hosting erişimi ve güvenli secret yönetimi netleşince kur.

## Koruma kuralları

- `main` dalı değiştirilmedi.
- 3D MapLibre harita deneyimi, BEN | Harita | + | Mesajlar | Profil navigasyonu ve mevcut turkuaz/koyu tema korunmalı.
- Kaynakta veya testte doğrulanmayan özellikler çalışıyor diye işaretlenmemeli.


## V217–V224 ek çalışması

- PHP MIME algılama katmanı MP3, M4A, AAC, WAV, OGG ve FLAC imzalarını tanıyacak şekilde genişletildi.
- Medya upload endpoint'i doğrulanmış audio MIME türlerini kabul eder; ses dosyası boyutu 25 MB ile sınırlandırılır.
- MIME testlerine MP3/WAV/OGG/FLAC/M4A/AAC imza örnekleri eklendi.
- Sınır: Flutter tarafında dosya seçme, müzik anısı yayınlama ve ses oynatma akışı henüz eklenmedi. Bu yüzden müzik özelliği uçtan uca tamamlandı sayılmaz.


## Current-source recheck — V367 (13 Dec 2026)

The V214/V224 note that music memories lacked a Flutter end-to-end path is historical and no longer describes the current branch. In V367 source:

- `DeviceMediaCapture.pickAudioFromDevice()` selects MP3, M4A, AAC, WAV, OGG and FLAC files and copies the selected file into the app's documents directory.
- `CreateMemoryScreen` exposes the music type, file selection and local music-memory draft.
- The account-scoped pending-memory pipeline uploads music through the retry-safe protected media endpoint and persists the returned URL before creating the server memory.
- `PhpMemoryRepository` maps the server `media_type=music` and protected `media_url` back into the Memory model.
- `MemoryFullscreenViewer` plays the protected audio with authenticated media headers and exposes play/pause and seek controls.

The code path is implemented; real-device audio selection, upload/retry, and playback still need explicit iOS and Android acceptance tests before being marked device-verified.
