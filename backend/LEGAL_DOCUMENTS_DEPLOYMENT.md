# BEN yasal belgeleri — bireysel geliştirici yayın hazırlığı

Bu belgeler uygulamadaki gözlemlenebilir veri akışlarına göre hazırlanmış taslaklardır; hukuk görüşü veya tamamlanmış KVKK/GDPR uyum belgesi değildir.

## Bireysel geliştirici modeli

- İlk yayın hazırlığında şirket kurulması varsayılmamıştır.
- İşletmeci/veri sorumlusu alanında geliştiricinin gerçek yasal adı kullanılmalıdır; ticari unvan uydurulmaz.
- Destek için ayrı bir BEN e-posta adresi belirlenmelidir; adres uydurulmaz.
- Mağaza doğrulamasında istenen yasal adres, kamuya açık politika sayfasına otomatik olarak kopyalanmamalıdır. Kamuya açık adres gerekliliği ve uygun iletişim adresi ayrıca doğrulanmalıdır.

## Tamamlanacak bilgiler

- Geliştiricinin gerçek yasal adı
- BEN destek e-postası ve kişisel veri başvuru kanalı
- Google Play dış hesap silme kaynağı: `https://api.bicanem.store/account-deletion.html` (API public web root'unda yayımlanmalı; hesap e-postasına doğrulama kodu gönderip doğrulama sonrası kalıcı silme yapar)
- Kamuya açık adres gerekip gerekmediği; gerekiyorsa uygun yasal iletişim adresi
- Sunucu ülkesi, barındırma şirketi ve alt hizmet sağlayıcıları
- Yedekleme, güvenlik kayıtları ve içeriklerin gerçek saklama/silme süreleri
- Harita ve STUN/TURN sağlayıcıları ile olası uluslararası veri aktarımları
- Coin/hediye/Premium ücret, kullanım ve iade şartları
- Uygulanacak hukuk, yetkili merciler, itiraz yöntemi ve yürürlük tarihi

## Yayına alma

1. Köşeli parantezli alanları gerçek geliştirici ve veri işleme bilgileriyle doldur.
2. Sağlayıcıları canlı yapılandırma ve sözleşmelerle karşılaştır.
3. Saklama sürelerini, yedekleme politikasını ve KVKK başvuru sürecini hukuk danışmanıyla doğrula.
4. Hesap silme sayfasını `https://api.bicanem.store/account-deletion.html` adresinde HTTPS üzerinden yayımla ve gerçek cihaz/tarayıcı ile isteği doğrula.
5. Gizlilik politikası ve kullanım koşullarını HTTPS altında herkese açık kalıcı URL'lerde yayımla.
6. URL'leri uygulama içi yasal bilgi ekranı ve mağaza kayıtlarıyla eşleştir.

Taslak uyarısı, bilgiler doğrulanmadan kaldırılmamalıdır.
