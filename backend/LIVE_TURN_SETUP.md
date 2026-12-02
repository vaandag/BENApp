# BENApp canlı yayın — TURN kurulumu

BENApp istemcileri `GET /api/live/ice-servers` çağrısıyla ICE sunucu listesini alır. API, Coturn REST kimlik bilgilerini kullanıcıya göre ve 1 saatlik süreyle imzalar. Paylaşılan sır yalnızca PHP sunucusunun ortam değişkeninde kalır.

## 1. Coturn hizmeti

Uygulama sunucusundan erişilebilir, sabit DNS adı olan bir TURN host'u kur. Örnek alan adı olarak `turn.example.com` kullanılmıştır; kendi alan adınla değiştir.

Coturn yapılandırmasının temel bölümü:

```ini
listening-port=3478
tls-listening-port=5349
fingerprint
use-auth-secret
static-auth-secret=REPLACE_WITH_A_LONG_RANDOM_SECRET
realm=turn.example.com
server-name=turn.example.com
no-cli
no-loopback-peers
no-multicast-peers
min-port=49160
max-port=49200
cert=/etc/letsencrypt/live/turn.example.com/fullchain.pem
pkey=/etc/letsencrypt/live/turn.example.com/privkey.pem
```

TLS kullanmayacaksan sertifika satırları ve 5349/TLS URL'si eklenmemelidir. Üretimde TURN/TLS önerilir. TURN host adının sertifikası geçerli olmalı.

## 2. Firewall ve DNS

- `turn.example.com` için A/AAAA kaydı oluştur.
- UDP 3478 ve TCP 3478 kontrol portlarını aç.
- TLS kullanılıyorsa TCP 5349'u aç.
- Relay UDP aralığı olarak 49160–49200 aralığını iki yönde aç.
- Sunucu NAT arkasındaysa Coturn'un public/private IP eşlemesini sağlayacak `external-ip` ayarını yap.

## 3. PHP API ortam değişkenleri

PHP API'nin çalıştığı hosting ortamına şu iki değeri ekle:

```env
BEN_TURN_URLS=turn:turn.example.com:3478?transport=udp,turn:turn.example.com:3478?transport=tcp,turns:turn.example.com:5349?transport=tcp
BEN_TURN_SHARED_SECRET=REPLACE_WITH_THE_SAME_RANDOM_SECRET
```

`BEN_TURN_SHARED_SECRET`, Coturn'daki `static-auth-secret` ile aynı olmalı. Gerçek değeri kaynak koduna, GitHub deposuna, mobil `--dart-define` değişkenlerine veya istemci loglarına koyma. Hosting panelinin Environment Variables / Secrets alanından kaydet ve PHP işçilerini yeniden başlat.

## 4. Doğrulama

Oturum açmış bir kullanıcıyla `GET /api/live/ice-servers` çağrısı yap. Başarılı yapılandırmada:

- `turn_available` değeri `true` olmalı.
- `ice_servers` içinde STUN ve TURN/TURNS URL'leri bulunmalı.
- TURN kaydında kısa süreli `username` ve `credential` olmalı.

Ardından iki farklı mobil ağda canlı yayın, izleme, sohbet ve hediye akışını dene. TURN yapılandırması yapılmadan STUN-only bağlantı her operatör ve NAT türünde garanti edilemez.
