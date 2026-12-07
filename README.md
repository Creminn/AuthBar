# AuthBar

Google Authenticator kodlarını macOS menü barında gösteren küçük, tamamen yerel bir uygulama.

- Gizli anahtarlar macOS **Keychain**'de saklanır; uygulama internete hiç bağlanmaz.
- Google Authenticator'ın "Hesapları aktar" QR kodunu (`otpauth-migration://`) ve `otpauth://` bağlantılarını içe aktarır.
- Bir koda tıklayınca panoya kopyalar; istediğin hesabın kodunu sürekli menü barında gösterebilirsin.
- İstersen doğrulama kodu alanlarını algılar ve kodu alanın yanında önerir ([Otomatik doldurma](#otomatik-doldurma)).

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

## Otomatik doldurma

Bir sitede ya da uygulamada doğrulama kodu alanına odaklandığında AuthBar, alanın hemen altında uygun hesabı önerir. Öneriye tıklayınca (ya da **⌃⌥A** ile) o anki kod alana yazılır. AuthBar formu göndermez; yalnızca rakamları yazar.

**Açmak için:** menüdeki **Otomatik doldur** kutusunu işaretle. macOS **Erişilebilirlik** izni ister (Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik). Özellik varsayılan olarak kapalıdır.

- **İlk kullanım:** Bir sitede ilk kez **Hesap seç** ile hesabı listeden seçersin; seçim o site (tam alan adı) için hatırlanır ve sonraki girişlerde hesap koduyla birlikte doğrudan önerilir. Listede, adı siteyle birebir eşleşen hesap (ör. `github.com` → GitHub) "ilk kullanım" etiketiyle en üstte durur; ama bir hesap yalnızca o sitede daha önce kullanıldıysa seçili gelir. Diğer durumda ok tuşlarıyla, arayarak ya da tıklayarak kendin seçersin. AuthBar bir hesabı yalnızca daha önce kullandığın sitede kendiliğinden önerir: her zamanki öneri yerine **Hesap seç** görüyorsan adres çubuğundaki alan adını kontrol et — benzer adlı sahte bir sitede olabilirsin.
- **Başka hesap:** Aynı sitede birden fazla hesabın varsa önerinin altındaki **Başka hesap…** ile listeyi açıp diğerini seçebilirsin. Yanlış eşleşen bir hesabı listede **Unut** ile o siteden ayırırsın.
- **⌃⌥A:** Öneri görünüyorsa ve hesap o sitede daha önce kullanıldıysa kodu yazar. Diğer her durumda hesap listesini açar; böylece algılanmayan alanlarda ve terminalde de kullanabilirsin (Enter seçer, Esc kapatır).
- **Kod hiçbir zaman kendiliğinden yazılmaz;** her zaman bir tıklama ya da kısayol gerekir. Öneri belirdikten ya da yer değiştirdikten sonraki ilk yarım saniyede tıklamalar yok sayılır. Hesap listesinden seçtikten sonra odak başka bir uygulamaya ya da siteye geçtiyse hiçbir şey yazılmaz (uyarı sesi duyulur).
- Site yalnızca `https` sayfalarında tanınır. Adres belirlenemezse ya da sayfa `https` değilse (`http://` sayfalar, yerel dosyalar, adresi olmayan iç çerçeveler) öneride **Site belirlenemedi** yazar: yalnızca hesap listesi sunulur ve seçim hatırlanmaz. Tarayıcının kendisi (adres çubuğu vb.) de site sayılmaz. Standart dışı bir port (ör. `https://site:8443`) ayrı bir sitedir.
- Chrome, Arc, Brave, Edge, Vivaldi ve Opera sayfa içeriğini ancak istendiğinde erişilebilirlik API'sine açar. AuthBar özellik açıkken bunu ister; özelliği kapatınca ya da AuthBar'dan çıkınca geri alır. Bu, tarayıcının biraz daha fazla kaynak kullanmasına yol açabilir.

**Ne okunur:** yalnızca odaktaki alanın tanımlayıcı bilgileri (türü, `id`/`class`, yer tutucu, etiket) ile sayfanın adresi ve başlığı. Alana yazdıkların okunmaz; hiçbir şey kaydedilmez ya da ağa gönderilmez. Saklanan tek şey "hangi sitede hangi hesap kullanıldı" eşleşmesidir (UserDefaults; gizli anahtar içermez).

**İmza notu:** Erişilebilirlik izni de uygulamanın imzasına bağlıdır. Ad-hoc imzada her derlemeden sonra izni yeniden vermen gerekir; sabit bir sertifika kullanırsan (yukarıya bak) kalıcı olur.

SMS/e-posta ile gelen kodlar ve HOTP desteklenmez. Firefox denenmemiştir.

### Geliştirme

```sh
swift test                         # algılama ve eşleştirme testleri
swift build && .build/debug/AuthBar --probe 30   # odaktaki alanın bilgilerini ve algılama sonucunu yazdırır
```

`--probe` yalnızca hata ayıklama derlemesinde vardır (`build.sh` ile üretilen uygulamada yoktur); onu başlatan uygulamanın (ör. Terminal) Erişilebilirlik iznini kullanır, hesap bilgisi yazdırmaz ve hiçbir şey yazmaz. `Tests/Manual/otp-fields.html` farklı alan türlerini içeren bir deneme sayfasıdır (`?cycle=1` odağı alanlar arasında dolaştırır).

## Güvenlik notu

- Dışa aktarma QR kodu tüm 2FA anahtarlarını içerir. QR'ın ekran görüntüsünü/fotoğrafını aktardıktan sonra sil.
- AuthBar ağ bağlantısı kurmaz. Anahtarlar yalnızca macOS Anahtar Zinciri'nde durur; başka bir uygulama onları ancak sen parolanla izin verirsen okuyabilir.
- **Yalnızca bu depodan kendi derlediğin kopyayı kullan.** Hazır derlenmiş bir `AuthBar.app` dağıtılmıyor. Başkasının derlediği kopya aynı ada ve görünüme sahip olur, ama içinde ne olduğunu bilemezsin: kaynağını bilmediğin bir kopyaya Anahtar Zinciri ya da Erişilebilirlik izni verme.
- `build.sh` uygulamayı "hardened runtime" ile imzalar; böylece başka programlar AuthBar'ın içine kod yükleyip onun izinlerini kullanamaz. Bu korumadan önce derlenmiş eski bir kopyan varsa yeniden derleyip onunla değiştir.

## Lisans

MIT. Bu proje [ozo-beep/AuthBar](https://github.com/ozo-beep/AuthBar) temel alınarak geliştirilmiştir.
