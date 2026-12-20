# BEN World — Harita reklamları API dağıtımı

## Canlı sunucu kontrolü (20 Aralık 2026)

Canlı API'ye doğrudan istekle şu sonuçlar doğrulandı:

- `GET /api/health` → HTTP 200, `version: "200"`
- `GET /api/places/search?q=ist` → HTTP 200
- `GET /api/regions/resolve?lat=41.0082&lng=28.9784` → HTTP 200
- `GET /api/regional/rooms?lat=41.0082&lng=28.9784` → HTTP 200
- `GET /api/map/ads?south=40.9&west=28.8&north=41.2&east=29.1` → HTTP 404, `Endpoint bulunamadı`
- `GET /api/admin/map-ads` → HTTP 404, `Endpoint bulunamadı`

Bu sonuç, API'nin ve World modülünün geri kalanının çalıştığını; yalnızca harita reklamı rotalarının canlı backend'de bulunmadığını gösteriyor.

## Uygulamanın kullandığı endpoint'ler

- `GET /api/admin/map-ads` — kampanyaları listeleme
- `POST /api/admin/map-ads` — yeni kampanyayı taslak kaydetme
- `POST /api/admin/map-ads/{id}/status` — kampanya durumunu değiştirme
- `GET /api/map/ads?south=...&west=...&north=...&east=...` — görünür harita alanındaki aktif kampanyalar

Mobil istemcinin `admin/map-ads` yolu, bu geliştirme dalındaki World router ile eşleşiyor. Canlıda aynı yolun 404 dönmesi, mobil koddan ziyade sunucu dosyalarının geride kaldığını kanıtlıyor.

## Neden tam backend dağıtımı yerine hedefli yama?

Canlı sunucuda yer arama, bölge çözümleme ve bölgesel oda rotaları zaten çalışıyor. Bu nedenle bütün API'yi değiştirmek gereksiz risk olur.

`backend/deploy_world_map_ads.sh` yalnızca şu dört kod dosyasını günceller:

- `core/api_router.php`
- `modules/trust/content_filter.php`
- `modules/progression/routes.php`
- `modules/progression/service.php`
- `modules/world/routes.php`
- `modules/world/map_ads.php`
- `modules/world/migrations.php`

Betik; canlı API'nin V200 olduğunu, mevcut modüler World altyapısını ve SQLite veritabanı konumunu doğrular. Migration tablosunda yalnızca `021_world_map_ads` kaydını ve `map_ad_campaigns` tablosunun birbiriyle tutarlı olup olmadığını kontrol eder. Tüm GitHub migration planını canlı veritabanıyla karşılaştırmaz; çünkü canlı sunucudaki modül tanımları GitHub dalından eski olabilir.

`--apply` aşamasında:
1. Yedi hedefli kod dosyasını yedekler.
2. SQLite veritabanının tutarlı bir `VACUUM INTO` kopyasını alır.
3. Yedi hedefli kod dosyasını kurar ve PHP-FPM servisini yeniden yükleyerek OPcache içindeki eski kodun devrede kalmasını önler. Servis bulunamaz veya yeniden yükleme başarısız olursa eski kod dosyalarını geri yükler.
4. Kurulu `modules/world/migrations.php` içinden yalnızca üç SQL ifadesi bulunan `021_world_map_ads` migration'ını tek SQLite transaction'ında uygular ve migration kaydını ekler. Diğer modüllerin bekleyen geçişlerini çalıştırmaz.
5. Admin endpoint'inin oturumsuz HTTP 401/403 verdiğini ve public map endpoint'inin HTTP 200 döndürdüğünü doğrular.
6. Doğrulama başarısız olursa önceki hedefli kod dosyalarını geri yükler. Güvenli olmak için eklenen veritabanı tablosunu otomatik silmez.

Veritabanı, kullanıcı yüklemeleri, public uploads ve private media klasörleri hiçbir zaman üzerine yazılmaz. Yedekler API kökünün içindeki `.deploy-backups/world-map-ads-<tarih>/` dizininde tutulur.

## Sunucuda çalıştırma

Sunucuya SSH ile bağlan. API projesinin bulunduğu dizin, `public/index.php`, `core/`, `modules/` ve `data/ben.sqlite` dosyalarını içeren kök dizindir. Nginx'in `root` değeri genellikle bu dizinin `public` alt klasörünü gösterir. Örneğin Nginx root `/var/www/benapp/public` ise betiğe verilecek API kökü `/var/www/benapp` olur. Bu yalnızca örnektir; gerçek yolu sunucuda doğrula.

Önce güncel dalı geçici klasöre al:

```bash
git clone --depth 1 --branch ui/ben-design-system-v1 \
  https://github.com/vaandag/BENApp.git /tmp/benapp-api-patch
cd /tmp/benapp-api-patch
```

Önce salt okunur dağıtım kontrolünü çalıştır. Betik kod yammasını yüklemez ve yeni harita reklamı migration'ını çalıştırmaz; ancak mevcut API'ye GET kontrolleri gönderir. Mevcut PHP front controller normal başlangıç migration/legacy-medya mantığını çalıştırabilir:

```bash
bash backend/deploy_world_map_ads.sh /var/www/benapp \
  https://api.bicanem.store/api --dry-run
```

`/var/www/benapp` yerine sunucudaki gerçek API kökünü yaz. Dry-run bütün ön kontrolleri, izole PHP testlerini ve bekleyen migration durumunu gösterir. Dağıtım dosyalarını değiştirmez ve harita reklamı migration'ını uygulamaz; buna rağmen GET istekleri mevcut API'nin kendi başlangıç mantığını tetikleyebilir.

Dry-run başarıyla biterse ve sunucu dizinine yazma yetkin varsa gerçek dağıtımı çalıştır:

```bash
bash backend/deploy_world_map_ads.sh /var/www/benapp \
  https://api.bicanem.store/api --apply
```

Dizin için yükseltilmiş yetki gerekiyorsa aynı komutu `sudo bash ...` ile çalıştırabilirsin. SSH parolanı veya özel anahtarını sohbete gönderme.

## Başarı ölçütü

Dağıtımdan sonra:

- `GET /api/admin/map-ads` oturumsuz istekle HTTP 401 veya 403 vermeli. Bu, endpoint'in bulunduğunu ve yetki kontrolüne ulaşıldığını kanıtlar.
- `GET /api/map/ads?... ` HTTP 200 ve `ok: true` içeren JSON dönmeli.
- Yönetici hesabıyla giriş yapıp gerçek bir taslak kampanya kaydı oluşturulmalı. Başarılı yanıtta pozitif bir `id` ve `status: "draft"` dönmeli.

Yeni kampanyalar otomatik olarak yayına alınmaz. Yönetici ayrıca onaylayıp yayına alır.

## Kalite kontrolleri

- `backend/tests/map_ads_test.php` — kampanya doğrulama, kaydetme, durum ve coğrafi kapsam.
- `backend/tests/world_routes_test.php` — GET, POST, durum güncelleme ve yönetici yetkisi.
- `backend/deploy_world_map_ads.sh` — dağıtım öncesi/sonrası kontroller ve geri dönüş hazırlığı.
