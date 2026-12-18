# BENApp Platform Denetimi — 18 Aralık 2026

> İlk kaynak envanteri 14 Aralık'ta hazırlanmıştır; mağaza durumu ve son doğrulama 18 Aralık 2026'da güncellenmiştir.

- Denetlenen dal: \`ui/ben-design-system-v1\`
- Denetim başlangıç commit'i: \`f7551856defb14ac5fd5596e732124bbde0ac07b\`
- Kapsam: kaynak kodu envanteri, ana uygulama kabuğu, ekranlar, feature/repository katmanı, PHP API modülleri, şema/migrasyonlar, testler ve CI yapılandırması.
- Bu belge bir kaynak kodu ve otomatik test denetimidir. Gerçek cihaz, App Store/Google Play gönderimi, üretim yük testi, penetrasyon testi veya tüm kullanıcı akışları için uçtan uca kabul testi yapıldığı anlamına gelmez.

## 1. Uygulamanın mevcut kapsamı

Güncel kaynak envanterinde 493 dosya bulunuyor. Denetimin ilk envanteri 489 dosyaydı; bu belge oluşturulduktan sonra denetim testleri ve bildirim hedef çözümleyicisi eklendi. Bunların içinde:

| Alan | Kaynak envanteri |
|---|---:|
| Flutter ekran dosyası | 36 |
| \`lib/features\` altındaki Dart dosyası | 38 |
| Backend modülü | 10 |
| PHP test dosyası | 26 |
| Flutter test dosyası | 35 |

Bu envanter dosya sayısıdır; tamamlanma yüzdesi veya her ekranın kabul testinden geçtiği anlamına gelmez.

### Ürün kabuğu ve navigasyon

Ana uygulama kabuğu \`MainScreen\` içinde beş ana hedefi korur:

**BEN | Harita | + | Mesajlar | Profil**

Ana sekmeler arasında geçişte sayfalar \`Offstage\` ile saklanır. 3D MapLibre haritası tek bir canlı yüzey olarak tutulur ve Profil'in kişisel harita önizlemesinde de aynı native harita örneği kullanılır. Bu, aynı ekranda iki ayrı MapLibre örneği üretme riskini azaltır.

### İstemci mimarisi

- \`AppDependencies\` uygulamanın composition root'u; API istemcisi ve repository'ler ortak graph üzerinden oluşturulur.
- HTTP çağrıları merkezi \`ApiClient\` üzerinden yapılır. Bearer token, istek zaman aşımı, güvenli yeniden deneme ve özel medya URL çözümleme davranışları bu katmanda yönetilir.
- Kimlik, anılar, medya, sosyal, mesajlaşma/bağlantı, güvenlik, ekonomi ve dünya işlemleri repository sözleşmeleriyle ayrılmıştır.
- Anıların yerel taslak/senkronizasyon hattı kullanıcı hesabı kimliğini kontrol eder. Medya yüklemesinden dönen adres, anı oluşturma isteği öncesinde yerel kayda yazılır; tekrar denemede aynı medya dosyasını yeniden yüklememek üzere tasarlanmıştır.

### Backend modülleri

PHP API kaynak ağacında 10 modül bulunur:

- Identity
- Memories
- Media
- Social
- Connect
- Trust
- Economy
- Progression
- World
- Ortak API/router ve şema katmanı

Backend tarafında SQLite tabanlı şema/migrasyon sistemi ve modül testleri vardır. Üretim ortamının gerçek veritabanı/hosting yapılandırması bu kod envanterinden tek başına doğrulanamaz.

## 2. Özellik alanlarının kaynak kodu durumu

| Alan | Kaynakta görülen yapı | Yayın öncesi gereken kanıt |
|---|---|---|
| Hesap ve oturum | Oturum geri yükleme, Bearer token, parola değiştirme/kurtarma, hesap silme | iOS/Android gerçek cihazda giriş, oturum yenileme ve hesap değişimi |
| Anı oluşturma | Metin, fotoğraf, video, konum, müzik türleri; Story ve kalıcı anı ayrımı | Kamera/galeri/mikrofon/konum izinleri ve başarısız upload kurtarma |
| Medya | Korumalı medya uçları, MIME doğrulaması, yükleme ve özel medya başlıkları | Büyük dosya, zayıf ağ, tekrar deneme, iOS/Android playback |
| BEN akışı | Keşif ve takip akışları, imleç tabanlı sayfalama, yerel bekleyen anılar | Uzun akış, yinelenen kayıt ve ağ kesintisi kabul testi |
| 3D BEN World | MapLibre, viewport sorguları, kümeler, yoğunluk hücreleri, tekil anı kartları, yer arama ve bölgesel etiket | Farklı cihaz boyutları, dünya sınırları, düşük bağlantı ve uzun harita oturumu |
| Anı Ağacı ve rozetler | Kalıcı anıların yıl/ay dalları, konum izleri ve sunucu rozet ilerlemesi | Boş profil, çok yıllı veri ve çok sayıda anı ile görsel kabul testi |
| Sosyal etkileşim | Profil, takip, yorum, beğeni, kaydetme | Gizli profil, engelleme ve izin kombinasyonlarının uçtan uca testi |
| Mesajlaşma | Konuşmalar, mesaj gönderme/okuma ve mesaj hedefli bildirim yönlendirmesi | İki hesapla gerçek zamanlı mesajlaşma ve çevrimdışı geri dönüş |
| Bildirimler | Bildirim imleci, okunmamış sayısı, hedef türü/kimliği ile yönlendirme ve eski kayıtlar için detay fallback'i | Her bildirim türü için gerçek kaynak → hedef ekran kabul testi |
| Canlı yayın | WebRTC yayın/izleyici, signaling, peer heartbeat/recovery, canlı sohbet ve hediye akışı | En az iki fiziksel cihaz ve farklı operatör/Wi-Fi ağlarında TURN testi |
| Ekonomi | Jeton cüzdanı/işlemleri, canlı hediye kayıtları ve yayıncı kazanç özeti | Gerçek ödeme sağlayıcısı, iade/chargeback ve finansal mutabakat testleri |
| Güvenlik ve yönetim | Şikâyet, engelleme/gizlilik, yönetici duyuruları ve harita reklamı taslak/yayın akışı | Yönetici hesabı yapılandırması, moderasyon prosedürü ve operasyon kabul testi |

## 3. Otomatik doğrulama

Denetim başlangıç commit'i \`f755185\` için GitHub Actions Quality Gate çalışması \`49170231714\` başarılıydı. Çalışma; PHP sözdizimi ve seçilmiş PHP davranış testlerini, Flutter Analyze ve Flutter test paketini çalıştırır.

- En güncel başarılı çalışma: [GitHub Actions 49173500116](https://github.com/vaandag/BENApp/actions/runs/49173500116) — commit a899bf0.
- Test paketi, kaynak ağacındaki 26 PHP ve 35 Flutter test dosyasını kapsayacak şekilde yapılandırılmıştır.
- CI başarısı gerçek cihaz kamerası/mikrofonu, App Store imza/dağıtımı, TURN relay erişimi, üretim backend deploy'u veya performans yükünü kanıtlamaz.

## 4. Önemli tutarlılık ve kullanılabilirlik bulguları

### Çözüldü — Tema seçimi ve tek tasarım sistemi

18 Aralık 2026 kontrolünde Ayarlar ekranında gerçekte bulunmayan Açık/Koyu/Sistem seçenekleri kaldırılmış; tek koyu/turkuaz BEN görünümü korunmuştur. AppTheme.light() ve AppTheme.dark() aynı koyu tasarım sistemini döndürmektedir. Eski denetimdeki “Açık tema seçeneği yanlış davranıyor” bulgusu artık güncel değildir. Bu ürün yönü korunacak; tam açık tema ayrı ve kapsamlı bir çalışma olmadan seçenek olarak sunulmayacaktır.

### P1 — Üretim backend dağıtımı CI'dan bağımsız

Quality Gate PHP kodunu test eder; backend dosyalarını üretim hosting hesabına dağıtmaz. GitHub'a PHP değişikliği göndermek tek başına üretim API'sini güncellemez. Hosting erişimi, yedekleme, geri alma planı ve gizli anahtar yönetimi doğrulanmadan otomatik deploy kurulması güvenli değildir.

### P1 — Canlı yayın ağ başarısı gerçek TURN altyapısına bağlı

Kaynakta WebRTC ve ICE yapılandırması bulunur. TURN adresleri ve paylaşılan gizli anahtar sunucuda yapılandırılmadığında istemci STUN ile denemeye devam edebilir; bazı operatör/NAT kombinasyonlarında bu yeterli olmaz. CI ICE kimlik bilgisi üretimini test etse de gerçek relay erişimini kanıtlamaz.


### P2 — Canlı sohbetin okuma kotası ile istemci aralığı eşleştirildi

Canlı sohbet API'si kullanıcı başına saatte 900 okuma ile sınırlandırılmışken istemci eski durumda her 2 saniyede bir sorgu yapıyordu (yaklaşık 1.800 okuma/saat). Bu, tek bir açık yayında bile yaklaşık yarım saat sonra 429 yanıtlarına yol açabilirdi. İstemci sorgusu 6 saniyeye (yaklaşık 600/saat) indirildi; 429 durumunda 20 saniyelik geçici geri çekilme uygulanıyor. Bu davranış `LiveChatPollingPolicy` testleriyle sabitlendi.

### P2 — Koyu/turkuaz tema tutarlılığı

Tek tema tercihi netleştirildi. Kalan görsel iş, farklı ekran ve gerçek cihaz boyutlarında aynı renk/typography/component kurallarının bozulmadığını doğrulamaktır; yeni bir tema seçici eklenmemelidir.

### P2 — Dünya/ülke/şehir/mekân seviyeleri veri sağlayıcısına bağlı

Yer arama ve ters coğrafi çözümleme Nominatim/OpenStreetMap üzerinden çalışır; sonuçların ayrıntısı ülke ve yerleşim türüne göre değişebilir. Bölge etiketi için önbellek ve sağlayıcı hız sınırlaması vardır. Ülke seviyesi düğmesi mevcut kamerayı ülke ölçeğine uzaklaştırır; ülke sınır poligonları veya her ülke için doğrulanmış merkez/bounds verisi anlamına gelmez.

### P2 — Harita reklamı ilk sürümü yönetici kontrollüdür

Mevcut akış yönetici tarafından gerçek işletme koordinatı girilmesi, taslak oluşturulması, kontrol ve yayına alma üzerine kuruludur. İşletme self-servis başvurusu, reklam ödemesi/bütçesi, gösterim-tıklama raporu, faturalama ve ticari doğrulama ayrı geliştirme alanlarıdır. Kullanıcıya reklam olduğu açıkça gösterilmelidir.

### P2 — Erişilebilirlik genel kabul testi tamamlanmış değil

Bu dilimde ana ve ikincil navigasyona sekme adı/seçili durumu semantiği eklendi; yeni anı oluştur düğmesi ekran okuyucu adı ve eylemi aldı. Harita tekil anı pinleri, yoğunluk baloncukları ve sponsorlu işletme baloncukları da okunabilir ad/hint ve düğme eylemi taşıyor. Kümelerde bu semantik zaten vardı. test/ben_navigation_accessibility_test.dart alt menünün ad ve seçili durumunu doğrular.

Klavye/ekran okuyucu, metin büyütme, kontrast, büyük dokunma hedefi ve harita dışındaki tüm özel kart/menü etkileşimlerini kapsayan bütün-uygulama kabul testi hâlâ gereklidir. Bu iyileştirmeler tam WCAG veya mağaza erişilebilirlik onayı değildir.

### P2 — Bildirimlerin kaynak-hedef sözleşmesi ve cihaz testi tamamlanmalı

- NotificationDestination.fromNotification artık bildirim türü ve eski alan adlarını tek domain kuralında çözümler: beğeni, yorum, yorum yanıtı, yorum beğenisi, takip, mesaj, canlı hediye, duyuru ve eksik hedef.
- test/notification_destination_test.dart bu hedef türlerini, eski alan adlarını ve eksik/bozuk kimlik fallback'ini doğrular.
- Backend bildirim üreticileri incelendi: takip bildirimi kullanıcı hedefini, mesaj bildirimi gönderen hesabı, canlı hediye bildirimi canlı yayın kimliğini taşır; yorum üreticileri de anı ve yorum kimliğini kaydeder.
- Backend'deki bildirim ve yorum testleri kaynak olayların target alanlarını doğrular.

Kalan iş: her gerçek bildirim üreticisi → API feed → bildirim listesi → hedef ekran akışını iki hesapla uçtan uca çalıştırmak. Bu denetimde gerçek push teslimi veya fiziksel cihaz navigasyonu test edilmedi.

## 5. Mağaza yayın durumu — 18 Aralık 2026

Bu bölüm kaynak kodu ve CI yapılandırmasının denetimidir; mağaza hesaplarında gönderim yapıldığı veya imzalı paket alındığı anlamına gelmez.

| Alan | Şu an doğrulanan durum | Kalan yayın işi |
|---|---|---|
| Android uygulama kimliği | com.ben.app | Play Console kaydıyla aynı olduğunun hesabında teyidi |
| Android hedef API | targetSdk = 36 | Mağaza yüklemesi öncesi son politika kontrolü |
| Android mağaza paketi | İmzalı Google Play AAB iş akışı eklendi: .github/workflows/android-store-release.yml | Keystore ve dört Actions secret girilmeli; iş akışı varsayılan main dalına alındıktan sonra çalıştırılmalı; AAB Play Console'a gönderilmeli |
| iOS Bundle ID | Hâlâ com.example.mobile | Apple Developer hesabında rezerve edilen BEN Bundle ID ile değiştirme |
| iOS paketi | Mevcut iş akışı imzasız SideStore IPA üretir | Apple Distribution sertifikası, provisioning profile, Team ID/App Store Connect bağlantısı ve imzalı App Store arşivi |
| Gizlilik ve koşullar | Her iki HTML belge de placeholder içeren yayın öncesi taslak | Gerçek veri sorumlusu, destek, alt işleyen/ülke, saklama ve silme bilgileri; hukuki inceleme; herkese açık HTTPS URL |
| Bildirim teslimi | Uygulama içi bildirim listesi ve foreground polling mevcut | APNs/FCM uzaktan bildirim henüz bağlı değil; ilk sürüm kapsamı ve kullanıcıya açıklaması kararlaştırılmalı |
| Canlı yayın | WebRTC/ICE kodu ve TURN credential üretimi testli | Gerçek TURN servisi/env ayarları ve iki farklı ağda cihaz testi |
| Parola kurtarma | Resend entegrasyonu kodda | BEN_RESEND_API_KEY, doğrulanmış BEN_MAIL_FROM ve gerçek e-posta kabul testi |
| Hesap silme | Uygulama içinde parola onaylı silme + herkese açık e-posta kodlu web silme sayfası ve API akışı | Üretim public root'una dağıtım, Resend env ayarları, HTTPS tarayıcı testi ve Play Console URL kaydı |
| UGC moderasyonu | Şikâyet/engelleme/yönetici kuyruğu mevcut; ortak Trust metin filtresi memory/profile/comment/message/live/regional/clan alanlarına bağlı | Production operator term list, image/video review, timely staffed response, published support contact, appeals process and device acceptance |
| Coin paketi satın alma | Native mağaza arayüzü var; API purchases_enabled=false döndürüyor ve doğrulama endpoint'i 503 ile fail-closed | Apple/Google makbuz/transaction doğrulaması, refund/revocation reconciliation ve sandbox testleri; ilk sürümde gerçek para ile jeton satışı kapalı kalmalı |
| Backend üretim operasyonu | Yerel geliştirme/test ve migrasyon kodu mevcut | Üretim sunucusunda deploy, erişim/izinler, yedekleme, geri yükleme ve izleme kanıtı |
| Gerçek cihaz kabulü | Bazı iPhone etkileşimleri kullanıcı tarafından daha önce doğrulandı | Güncel sürümle iPhone + Android tam kritik akış/regresyon turu |

### 5.2 Kullanıcı içeriği ve hesap silme kabulü

- Profil ekranında parolayla doğrulanan kalıcı hesap silme akışı vardır; backend hesapla ilişkili verileri temizleyen ve test edilen bir API sunar.
- Uygulama içi Gizlilik Politikası ve Kullanım Koşulları ekranları bulunur, ancak mevcut metinler açıkça YAYIN ÖNCESİ TASLAK uyarısı gösterir.
- Trust modülü içerik/kullanıcı şikâyeti, kullanıcı engelleme ve admin kuyruğunda open/resolved/rejected durumlarını destekler.
- Shared `backend/modules/trust/content_filter.php` now performs a configurable Unicode whole-word/phrase pre-filter before user text is published. It covers memories, profile text, comments, direct messages, live/regional chat, clan names/descriptions/messages and clan events/missions; private Journal entries are intentionally excluded.
- Production must set `BEN_MODERATION_REQUIRED=1` and a reviewed JSON array in `BEN_MODERATION_BLOCKED_TERMS_JSON`. Missing/malformed configuration returns 503 before a new/edit user-text write. The list is intentionally not guessed or committed in source; the operator must review the language/content policy.
- This is only a baseline text pre-filter. It does not classify images/video, detect context-dependent abuse or provide a staffed response/appeals workflow. Publish a support contact and define/timestamp human report review before claiming full Apple UGC compliance.
- Google Play için uygulama içi silmeye ek olarak uygulamayı yeniden yüklemeyi gerektirmeyen herkese açık web silme kaynağı gerekir. `backend/public/account-deletion.html` artık e-posta doğrulama kodu ve kalıcı silme akışını sunar; beklenen adres `https://api.bicanem.store/account-deletion.html`.
- Yeni `/api/account/deletion/request` ve `/api/account/deletion/confirm` uçları 15 dakikalık, tek kullanımlık, hash saklanan 8 haneli kod ve beş deneme sınırı kullanır; doğrulama sonrası mevcut `ben_delete_account_data()` temizliği çalışır. E-posta gönderimi mevcut Resend env anahtarlarını kullanır.
- Kalan kanıt: backend'i üretim public root'una dağıt, `BEN_RESEND_API_KEY` ve doğrulanmış `BEN_MAIL_FROM` ayarla, gerçek HTTPS sayfasından istek/doğrulama/silme akışını test et ve URL'yi Play Console Data Safety alanına gir. Bu denetimde canlı sunucuda henüz çalıştırılmadı.

### 5.1 Güncel mağaza paketi hattı

- Google Play iş akışı kaynak dalına eklendi; kalite aşamasında PHP sözdizimi ve tüm backend/tests/*_test.php dosyaları, Flutter Analyze ve Flutter testleri çalıştırılır.
- Son kalite çalışması [GitHub Actions 50376899136](https://github.com/vaandag/BENApp/actions/runs/50376899136) başarılıdır.
- Build aşaması özel upload keystore ile release AAB üretir ve imzayı doğrular. Bu workflow bu denetimde henüz imzalı AAB üretmedi; gerekli Actions secret'ları henüz doğrulanmadı.
- GitHub, manuel workflow_dispatch iş akışını varsayılan dalda görünür/çalıştırılabilir kılar. Dosya feature branch'te bulunduğu için varsayılan dala alınmadan GitHub Actions arayüzünden başlatılamaz.
- Geliştirme dalı ile main arasında büyük bir tarih farkı vardır. Mevcut karşılaştırma ui/ben-design-system-v1 dalını 1.298 commit önde ve 2 commit geride gösteriyor. Bu nedenle bu denetim sırasında main üzerine otomatik merge veya force update yapılmamıştır. Önce karşılaştırma/review ve açık merge kararı gerekir.

## 6. Yayın öncesi kabul listesi

- [ ] iOS ve Android'de kayıt, giriş, oturum geri yükleme, parola kurtarma ve hesap silme
- [ ] Fotoğraf/video/müzik seçme, yükleme, tekrar deneme ve oynatma
- [ ] Konum izni reddedildiğinde ve GPS kapalıyken anı oluşturma davranışı
- [ ] 3D haritada dünya çapında arama, ülke/şehir/mekân geçişleri, kümeler ve boş alanlar
- [ ] Bildirim türlerinin doğru gönderi, yorum, profil, konuşma veya canlı odayı açması
- [ ] İki farklı ağdaki iki fiziksel cihazla canlı yayın, izleyici, ses/video ve yeniden bağlanma
- [ ] Moderasyon, engelleme, gizli profil, veri silme ve admin yetkileri
- [ ] Ekran okuyucu, metin ölçekleme, klavye ve kontrast kabul testi
- [ ] Üretim API dağıtımı, veritabanı yedeği ve geri alma senaryosu
- [ ] App Store/Google Play imza, gizlilik beyanı, izin metinleri, mağaza görselleri ve yayın yapılandırması

## 7. Korunacak ürün kararları

- Ana navigasyon: **BEN | Harita | + | Mesajlar | Profil**
- 3D MapLibre ana haritası korunur; 2D harita ile değiştirilmez.
- Harita BEN'in ana keşif yüzeyidir.
- Story ve kalıcı anı ayrı içerik türleri ve ayrı arşivler olarak kalır.
- Profilde Anı Ağacı, kişisel harita, rozetler ve XP ilişkili deneyim korunur.
- Koyu/turkuaz BEN kimliği, harita pinleri, kümeler ve alt menü korunur.
- Üretim sunucusunda doğrulanmamış özellik çalışıyor olarak işaretlenmez.

## 8. Önerilen geliştirme sırası

1. Tek koyu/turkuaz BEN görünümünü koru; tasarım tutarlılığını cihazlarda doğrula.
2. Erişilebilirlik etiketlerini ana ekranın dışındaki tüm özel kartlara, menülere ve harita kontrollerine genişlet.
3. Bildirim kaynaklarını iki gerçek hesapla uçtan uca hedef ekranlara bağlayıp cihaz kabul testlerini tamamla.
4. Haritada ülke sınırları/merkezleri, şehir bounds ve yer/anı kümesi sıralamasını veri sağlayıcısının gerçek kapsamına göre iyileştir.
5. Canlı yayın ve medya için iki cihazlı iOS/Android kabul testleri oluştur.
6. Reklam için ticari doğrulama, bütçe/ödeme ve performans raporlamasını ayrı bir ürün alanı olarak tasarla.
7. Üretim backend deploy, yedekleme ve geri alma prosedürünü hosting koşulları netleşince ele al.


## Session and password security hardening

- New bearer sessions are stored as prefixed SHA-256 digests, never as raw bearer values.
- Existing sessions upgrade on first successful use; run `php backend/tools/migrate_session_tokens.php` after deployment to migrate inactive legacy rows in safe batches.
- Registration, password change and password recovery share one minimum-eight-Unicode-character policy and a 72-byte bcrypt ceiling. Login remains backward compatible with older passwords.
- Dedicated backend tests cover legacy upgrade, bulk migration, digest-backed sessions, expiry/revocation and password-policy boundaries.
