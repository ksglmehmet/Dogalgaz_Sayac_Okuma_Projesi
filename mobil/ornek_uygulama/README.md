# Sayaç Okuyucu: örnek uygulama

`sayac_okuma_hatti` paketinin nasıl kullanılacağını gösteren deneme uygulaması (yalnızca Android). Bir saha
uygulaması değildir; ekranlar ölçüm, deneme ve eğitim verisi toplamak içindir.

| Ekran | Ne gösterir |
|---|---|
| Ana ekran | Modellerin yüklenme süresi ve YOLO'nun GPU'da mı CPU'da mı açıldığı. **Fotoğraf çek** / **Galeriden seç**: endeks, güvenler, adım adım süreler, düz tambur ve OCR'a giden parça |
| Canlı okuma | Kamera açık (30 kare/sn; üstteki düğmeyle 15). Tambur ekrandaki şeride hizalanır. Okuma sürerken gelen karelerin en neti saklanır, okuyucu boşalınca beklemeden okunur (bulanıksa okunmaz); son 5 okumanın 3'ü aynıysa sonuç kesinleşir, telefon titrer, kamera durur. 15 sn tambur bulunamazsa kamera durur, dokununca sürer. Ölçüm satırı: kameranın gerçek kare hızı, döngü süresi, aday sayısı, kesinleşme süresi (son ve ortalama). Üst çubukta **640×384 / 640×640** düğmesi şeridi okuyan YOLO'yu değiştirir (iki modeli aynı koşulda karşılaştırmak için). Fener düğmesi karanlık dolaplar için |
| Pil ölçümü (ana ekran) | Saniyede bir pilden çekilen akım: anlık ve ortalama mA, harcanan mAh, okuma başına mAh |
| Okuma kayıtları | Canlı okuma durunca (kesinleşti ya da donduruldu) **Doğru, kaydet** / **Yanlış, düzelt** (doğru endeks yazılır); seçimden hemen sonra yeni okuma başlar, kayıt arka planda yazılır. Ana ekranda kayıt sayısı ve **Paylaş (zip)** |

## Dosyalar

| Dosya | Ne yapar |
|---|---|
| `lib/main.dart` | Ana ekran: okuyucuyu bir kez yükler (`SayacOkuyucu.yukle()`), fotoğraf okuma |
| `lib/pil_olcer.dart` | Pil ölçümü (`pilDurumu()` ile saniyede bir örnek) ve ana ekrandaki kartı |
| `lib/canli_ekran.dart` | Canlı okuma: `CameraImage` → `KameraKaresi`, en net kare seçimi, oylama, çerçeve çizimi |
| `lib/kayit.dart` | Okuma kayıtları: kaydetme, doğru endeks penceresi, ana ekrandaki kart |
| `android/.../Kayit.kt` | Kayıtları `Download/SayacOkuma/`'ya yazar (MediaStore, Android 10+), zip'leyip paylaşım penceresini açar |
| `android/.../SayacUygulamasi.kt` | Flutter motorunu `Application`'da kurup önbelleğe koyar (arka plandan dönünce modeller yeniden yüklenmez) |
| `android/.../MainActivity.kt` | Önbellekteki motoru kullanır, kapanınca motoru öldürmez |
| `assets/modeller/` | Üç model: `tambur_yolo.tflite` (fotoğraf, 640×640), `tambur_yolo_serit.tflite` (canlı şerit, 640×384), `rakam_ocr.onnx` |

## Çalıştırma

Depo kökünde modelleri indirip uygulamanın varlıklarına kopyalayın (modeller git'te değildir):

```bash
python modeller/indir.py --mobil
mkdir -p mobil/ornek_uygulama/assets/modeller
cp modeller/tambur_yolo.tflite modeller/tambur_yolo_serit.tflite modeller/rakam_ocr.onnx mobil/ornek_uygulama/assets/modeller/
```

Sonra bu klasörde:

```bash
flutter pub get
flutter run --release                                      # USB ile bağlı telefona
flutter build apk --release --target-platform android-arm64   # APK: build/app/outputs/flutter-apk/
```

Flutter ve Android SDK kurmadan Docker'da derlemek: [docs/MOBIL.md](../../docs/MOBIL.md) § Docker'da derleme.
Paket yan klasörde olmalı (`pubspec.yaml`: `path: ../sayac_okuma_hatti`). Sürüm imzası için Flutter'ın
varsayılanı olan hata ayıklama anahtarı kullanılır; mağazaya göndermeden önce kendi anahtarınızı tanımlayın
(`android/app/build.gradle.kts`, `signingConfigs`).

## Okuma kayıtları (eğitim ve test verisi)

Her kayıt `Download/SayacOkuma/`'ya üç dosya yazar; ad doğru endeksle başlar:
`<endeks>_<tarih-saat>_<dogru|yanlis>.jpg` (en iyi kare: gösterilen endeksi veren okumalar içinde OCR güveni
en yüksek olanın bütün dik karesi), `..._ocr.png` (OCR'a giden parça), `....json` (okunan ve doğru endeks,
güvenler, tambur köşeleri, son 5 okuma, kare hızı, fener, cihaz).

Bilgisayara aktarma: ana ekranda **Paylaş (zip)** → e-posta, bulut ya da mesajlaşma uygulamasında **belge**
olarak gönderin (fotoğrafları "galeri" olarak göndermeyin; çoğu uygulama küçültür). Zip her seferinde bütün
kayıtları içerir; kopyası telefonda `Download/`'da kalır. Bilgisayarda, depo kökünde:
`python araclar/telefon_kayitlari.py <zip>` → `veri/telefon_kayitlari/` + `etiketler.csv` (daha önce alınanlar
atlanır). Bu klasör doğrudan `araclar/degerlendir.py` ile ölçülebilir ve eğitim verisine eklenebilir.

> Kayıtlar sayacın tam fotoğrafıdır; sayaç seri numarası, adres ya da kişisel bilgi görünebilir. Paylaşmadan
> önce [docs/VERI_VE_GIZLILIK.md](../../docs/VERI_VE_GIZLILIK.md)'ye bakın.

## Pil ölçümü yöntemi

Şarj kablosu çıkarılmış, ekran parlaklığı sabit (otomatik parlaklık kapalı), başka uygulama açık değilken.
Her durum için ana ekranda **Sıfırla → Başlat**, 60 sn bekle ya da işi yap, **Durdur**, satırları not et:

1. **Boşta:** ana ekranda hiçbir şey yapmadan 60 sn (ekranın ve uygulamanın taban tüketimi).
2. **Canlı mod, okuyor:** tamburu şeritte tutup kesinleşince "Yeni okuma"; 60 sn boyunca tekrarla.
3. **Canlı mod, durmuş:** kesinleşmiş ekranda 60 sn bekle (kamera durmuşken).
4. **Fotoğraf okuma:** galeriden 10 fotoğraf okut (okuma başına mAh).

**15 ve 30 kare/sn karşılaştırması:** 2. ve 3. durumu canlı ekrandaki düğmeyle iki kare hızında da yap.
2.'de ayrıca ölçüm satırındaki "Kesinleşme: ortalama … sn (… sayaç)" değerini not et. Aynı sayaçlarla ve aynı
ışıkta (ikisinde de bir kez loş ortamda) yapılırsa karşılaştırma anlamlı olur.

