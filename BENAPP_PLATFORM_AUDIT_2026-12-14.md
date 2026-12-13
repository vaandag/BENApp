# BENApp Platform Denetimi — 14 Aralık 2026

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

### P1 — Tema seçimi ile gerçek tasarım davranışı aynı değil

Ayarlar ekranında Açık tema, Koyu tema ve Sistem seçenekleri gösteriliyor; ancak \`AppTheme.light()\` de \`Brightness.dark\` üretiyor. Yani “Açık tema” gerçek bir açık tema sağlamıyor. Uygulamanın mevcut ürün dili tek ve koyu/turkuaz bir tasarım sistemi üzerine kuruluysa bu seçimler gizlenmeli veya açık tema bütün ekranlarda gerçekten uygulanmalıdır. Kısmi tema değişimi yeni görsel tutarsızlık yaratacağından ayrı bir tasarım kararı ve ekran kabul testi gerektirir.

### P1 — Üretim backend dağıtımı CI'dan bağımsız

Quality Gate PHP kodunu test eder; backend dosyalarını üretim hosting hesabına dağıtmaz. GitHub'a PHP değişikliği göndermek tek başına üretim API'sini güncellemez. Hosting erişimi, yedekleme, geri alma planı ve gizli anahtar yönetimi doğrulanmadan otomatik deploy kurulması güvenli değildir.

### P1 — Canlı yayın ağ başarısı gerçek TURN altyapısına bağlı

Kaynakta WebRTC ve ICE yapılandırması bulunur. TURN adresleri ve paylaşılan gizli anahtar sunucuda yapılandırılmadığında istemci STUN ile denemeye devam edebilir; bazı operatör/NAT kombinasyonlarında bu yeterli olmaz. CI ICE kimlik bilgisi üretimini test etse de gerçek relay erişimini kanıtlamaz.


### P2 — Canlı sohbetin okuma kotası ile istemci aralığı eşleştirildi

Canlı sohbet API'si kullanıcı başına saatte 900 okuma ile sınırlandırılmışken istemci eski durumda her 2 saniyede bir sorgu yapıyordu (yaklaşık 1.800 okuma/saat). Bu, tek bir açık yayında bile yaklaşık yarım saat sonra 429 yanıtlarına yol açabilirdi. İstemci sorgusu 6 saniyeye (yaklaşık 600/saat) indirildi; 429 durumunda 20 saniyelik geçici geri çekilme uygulanıyor. Bu davranış `LiveChatPollingPolicy` testleriyle sabitlendi.

### P2 — Tema sistemi kararının netleştirilmesi

BEN'in harita, profil ve ana akışta aynı koyu/turkuaz görsel dilini sürdürmesi mevcut ürün yönüyle uyumludur. Bu nedenle açık tema ya bütün uygulamada eksiksiz uygulanmalı ya da gerçek bir özellik olana kadar ayarlardaki seçenek olarak sunulmamalıdır.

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

## 5. Yayın öncesi kabul listesi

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

## 6. Korunacak ürün kararları

- Ana navigasyon: **BEN | Harita | + | Mesajlar | Profil**
- 3D MapLibre ana haritası korunur; 2D harita ile değiştirilmez.
- Harita BEN'in ana keşif yüzeyidir.
- Story ve kalıcı anı ayrı içerik türleri ve ayrı arşivler olarak kalır.
- Profilde Anı Ağacı, kişisel harita, rozetler ve XP ilişkili deneyim korunur.
- Koyu/turkuaz BEN kimliği, harita pinleri, kümeler ve alt menü korunur.
- Üretim sunucusunda doğrulanmamış özellik çalışıyor olarak işaretlenmez.

## 7. Önerilen geliştirme sırası

1. Koyu BEN görünümünü tek ve tutarlı tema olarak koru; tam açık tema ayrı bir tasarım projesi olarak ele alınmalı.
2. Erişilebilirlik etiketlerini ana ekranın dışındaki tüm özel kartlara, menülere ve harita kontrollerine genişlet.
3. Bildirim kaynaklarını iki gerçek hesapla uçtan uca hedef ekranlara bağlayıp cihaz kabul testlerini tamamla.
4. Haritada ülke sınırları/merkezleri, şehir bounds ve yer/anı kümesi sıralamasını veri sağlayıcısının gerçek kapsamına göre iyileştir.
5. Canlı yayın ve medya için iki cihazlı iOS/Android kabul testleri oluştur.
6. Reklam için ticari doğrulama, bütçe/ödeme ve performans raporlamasını ayrı bir ürün alanı olarak tasarla.
7. Üretim backend deploy, yedekleme ve geri alma prosedürünü hosting koşulları netleşince ele al.
