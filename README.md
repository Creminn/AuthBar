# AuthBar

Google Authenticator kodlarını macOS menü barında gösteren küçük, tamamen yerel bir uygulama.

- Gizli anahtarlar macOS **Keychain**'de saklanır; uygulama internete hiç bağlanmaz.
- Google Authenticator'ın "Hesapları aktar" QR kodunu (`otpauth-migration://`) ve `otpauth://` bağlantılarını içe aktarır.
- Bir koda tıklayınca panoya kopyalar; istediğin hesabın kodunu sürekli menü barında gösterebilirsin.

## Kurulum

Gereksinim: macOS 14+ ve Xcode (veya Xcode Command Line Tools).

```sh
git clone https://github.com/creminn/AuthBar.git
cd AuthBar
./build.sh
cp -R build/AuthBar.app ~/Applications/
open ~/Applications/AuthBar.app
```

### Güncellemelerde tekrarlanan izin istekleri

Varsayılan (ad-hoc) imza her derlemede değiştiği için macOS güncellemeden sonra Anahtar Zinciri iznini yeniden isteyebilir. Apple Developer sertifikan varsa her derlemede aynısını kullan:

```sh
security find-identity -v -p codesigning   # sertifikaları listele
AUTHBAR_SIGN_IDENTITY="<sertifika adı veya SHA-1>" ./build.sh
```

Yeni imzaya geçtikten sonra ilk açılışta bir kez daha izin istenebilir; **Her Zaman İzin Ver**'i seç. Anahtar Zinciri okunamazsa AuthBar mevcut hesapları korumak için ekleme ve silmeyi kapatır.

## Hesapları aktarma

1. Telefonda Google Authenticator → ☰ → **Hesapları aktar** → **Dışa aktar**.
2. Menü barındaki kalkan ikonu → **Hesap ekle…**
3. QR'ı okut: **Kamerayla tara** ile telefonu Mac'in kamerasına göster (ilk seferde kamera izni istenir), görsel dosyası seç, panodaki görseli kullan ya da **Ekrandan seç** ile ekrandaki QR'ı işaretle.

Çok hesap varsa Google Authenticator birden fazla QR üretir; hepsini sırayla (veya birden çok görsel seçerek) aktar. Kamera, **Bitti**'ye basana kadar taramaya devam eder.

## Kullanım

- Koda tıkla → panoya kopyalanır.
- Yıldıza tıkla (veya sağ tık → **Favorilere ekle**) → hesap listenin en üstüne sabitlenir ve neon mavi ile vurgulanır.
- Soldaki tutamacı sürükle (veya sağ tık → **Yukarı / Aşağı / En üste / En alta taşı**) → favoriler ve diğerleri kendi içinde sıralanır. Arama sırasında sıralama kapalıdır.
- Sağ tık → **Menü barında göster**: o hesabın kodu sürekli barda görünür.
- **Girişte aç**: Mac açılınca otomatik başlar.

Yalnızca TOTP (zamana dayalı) hesaplar desteklenir; HOTP hesaplar atlanır.

## Güvenlik notu

Dışa aktarma QR kodu tüm 2FA anahtarlarını içerir. QR'ın ekran görüntüsünü/fotoğrafını aktardıktan sonra sil.

## Lisans

MIT. Bu proje [ozo-beep/AuthBar](https://github.com/ozo-beep/AuthBar) temel alınarak geliştirilmiştir.
