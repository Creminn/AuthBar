# AuthBar

Google Authenticator kodlarını macOS menü barında gösteren küçük, tamamen yerel bir uygulama.

- Gizli anahtarlar macOS **Keychain**'de saklanır; uygulama internete hiç bağlanmaz.
- Google Authenticator'ın "Hesapları aktar" QR kodunu (`otpauth-migration://`) ve `otpauth://` bağlantılarını içe aktarır.
- Bir koda tıklayınca panoya kopyalar; istediğin hesabın kodunu sürekli menü barında gösterebilirsin.

## Kurulum

Gereksinim: macOS 14+ ve Xcode (veya Xcode Command Line Tools).

```sh
git clone https://github.com/ozo-beep/AuthBar.git
cd AuthBar
./build.sh
cp -R build/AuthBar.app ~/Applications/
open ~/Applications/AuthBar.app
```

## Hesapları aktarma

1. Telefonda Google Authenticator → ☰ → **Hesapları aktar** → **Dışa aktar**.
2. Menü barındaki kalkan ikonu → **Hesap ekle…**
3. QR'ı okut: görsel dosyası seç, panodaki görseli kullan ya da **Ekrandan seç** ile ekrandaki QR'ı işaretle.

Çok hesap varsa Google Authenticator birden fazla QR üretir; hepsini sırayla (veya birden çok görsel seçerek) aktar.

## Kullanım

- Koda tıkla → panoya kopyalanır.
- Sağ tık → **Menü barında göster**: o hesabın kodu sürekli barda görünür.
- **Girişte aç**: Mac açılınca otomatik başlar.

Yalnızca TOTP (zamana dayalı) hesaplar desteklenir; HOTP hesaplar atlanır.

## Güvenlik notu

Dışa aktarma QR kodu tüm 2FA anahtarlarını içerir. QR'ın ekran görüntüsünü/fotoğrafını aktardıktan sonra sil.
