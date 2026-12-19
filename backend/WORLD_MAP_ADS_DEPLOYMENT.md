# BEN World — Harita reklamları API dağıtımı

Bu dalda **Profil → Yönetim paneli → Harita reklamları** ekranı aşağıdaki API yollarını kullanır:

- `GET /api/admin/map-ads` — kampanyaları listeleme
- `POST /api/admin/map-ads` — yeni kampanyayı taslak kaydetme
- `POST /api/admin/map-ads/{id}/status` — kampanya durumunu değiştirme

Mobil ekranın çağırdığı yol `POST admin/map-ads` ile PHP World yönlendiricisindeki yol birebir aynıdır. Bu dalda POST route'u ve veritabanı migration'ı bulunur. Sunucudan `ENDPOINT_NOT_FOUND` / `Endpoint bulunamadı` dönüyorsa canlı API aynı backend sürümünü çalıştırmıyor veya istek PHP front controller'a ulaşmıyordur.

## Önemli sürüm notu

Bu özellik `ui/ben-design-system-v1` dalındaki modüler BEN API yapısına bağlıdır. Mevcut `main` dalında `backend/modules/world`, `backend/public/lib/world.php` ve ilgili modüler router bağlantısı bulunmadığından, yalnızca `map_ads.php` dosyasını sunucuya kopyalamak yeterli değildir.

Backend'i dağıtırken bu dalın **birbiriyle uyumlu backend sürümünü** kullan. Yalnızca World dosyalarını rastgele eski bir front controller'a ekleme; `public/index.php`, `core/api_router.php`, şema yükleyicisi ve modül yükleyicileri birlikte çalışır.

## Güvenli dağıtım sırası

1. Önce canlı backend dizininin ve SQLite veritabanının yedeğini al.
2. Aynı commit'ten gelen `backend/` paketini staging ortamında çalıştır. Mevcut veritabanı dosyasını, kullanıcı medya dosyalarını, yüklemeleri, PHP ortam değişkenlerini ve sunucu sırlarını üzerine yazma.
3. Nginx'in public root'unun `backend/public` olduğundan ve API yollarının PHP front controller'a yönlendirildiğinden emin ol. Mevcut Nginx/PHP-FPM ayarlarını kontrol etmeden değiştirme.
4. Üretim PHP ortamında `BEN_ADMIN_USER_IDS` değişkenine yönetici hesabının pozitif kullanıcı kimliğini tanımla. `BEN_DEBUG` üretimde kapalı kalmalı.
5. Yedek alındıktan ve staging doğrulandıktan sonra eş sürüm backend'i yayınla. İlk API isteğinde `ben_migrate()` World şemasındaki `map_ad_campaigns` tablosunu ve indekslerini oluşturur.
6. PHP-FPM worker'larını mevcut barındırma prosedürüne göre yenile ve endpoint kontrollerini yap.

## Endpoint doğrulaması

Sağlık kontrolü:

```bash
curl -i https://YOUR_API_HOST/api/health
```

Yönetici kimlik bilgisi olmadan:

```bash
curl -i https://YOUR_API_HOST/api/admin/map-ads
```

İkinci istekte **401 veya 403**, uygulama rotasının bulunduğunu ve yetkilendirme katmanına ulaşıldığını gösterir. **404 / ENDPOINT_NOT_FOUND**, route'un canlı backend'e henüz alınmadığını veya URL'nin front controller'a yönlenmediğini gösterir.

Yönetici oturumu ile gerçek taslak oluşturmayı da staging ortamında doğrula. Başarılı cevapta pozitif bir `id` ve `status: "draft"` dönmelidir. Kampanyalar otomatik yayına çıkmaz; yönetici ayrıca yayına almalıdır.

Repo kökünden genel rota tanılaması:

```bash
bash backend/tools/check_api_routes.sh https://YOUR_API_HOST/api
```

## Kalite kontrolü

`backend/tests/map_ads_test.php` veri doğrulama ve kampanya servislerini; `backend/tests/world_routes_test.php` ise GET, POST, durum güncelleme ve yönetici yetkisi route bağlantısını kontrol eder. Dağıtımdan önce kalite iş akışında her ikisi de yeşil olmalıdır.
