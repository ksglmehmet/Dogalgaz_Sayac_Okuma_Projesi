# Mobil: cihazda, internetsiz okuma

Endeks, sahadaki el terminalinde (Android) okunur: ağ ve sunucu gerekmez. İki parça var:

| Klasör | Ne |
|---|---|
| [`mobil/sayac_okuma_hatti/`](../mobil/sayac_okuma_hatti/) | Flutter eklenti paketi (yalnızca Android). Kendi uygulamanıza eklediğiniz kısım. Kullanım: paketin README'si |
| [`mobil/ornek_uygulama/`](../mobil/ornek_uygulama/) | Paketi kullanan deneme uygulaması: fotoğraf çek / galeriden seç, canlı okuma, okuma kayıtları, pil ölçümü |

Paketin ayrıntılı belgeleri: [hattın anlatımı](../mobil/sayac_okuma_hatti/doc/HAT.md),
[modellerin biçimi](../mobil/sayac_okuma_hatti/doc/MODELLER.md),
[ölçümler](../mobil/sayac_okuma_hatti/doc/OLCUMLER.md),
[bilinen sorunlar](../mobil/sayac_okuma_hatti/doc/BILINEN_SORUNLAR.md).

## En kısa kullanım

```dart
import 'package:sayac_okuma_hatti/sayac_okuma_hatti.dart';

final okuyucu = await SayacOkuyucu.yukle();          // uygulama açılırken bir kez (GPU hazırlığı birkaç sn)
final sonuc = await okuyucu.fotografOku(jpegBaytlari); // barkod okunduğu andaki kare
if (sonuc.durum == OkumaDurumu.tamam) {
  print('${sonuc.endeks}  (OCR güveni ${sonuc.ocrGuven})');
}
```

Canlı kamera için `kareOku(KameraKaresi(...))`; birkaç kareyi oylamak (son 5'in 3'ü aynı) tek kareden
güvenilirdir. Örnek: `mobil/ornek_uygulama/lib/canli_ekran.dart`.

## Gereksinimler

- Flutter 3.38+, Dart 3.10+; Android `minSdk` 24 (Android 7+), arm64.
- Modeller (`python modeller/indir.py --mobil`): `tambur_yolo.tflite` (~39 MB), `rakam_ocr.onnx` (~21 MB);
  isteğe bağlı `tambur_yolo_serit.tflite` (canlı şerit). APK ~119 MB (iki model + LiteRT + ONNX Runtime).
- iOS desteği yok (JPEG ve titreşim Android koduyla).

## Docker'da derleme (Flutter ve Android SDK kurmadan)

`mobil/` klasöründe:

```bash
docker run --rm -v "$PWD:/is" -v sayac-pub:/root/.pub-cache -v sayac-gradle:/root/.gradle \
  -v sayac-android-sdk:/opt/android-sdk-linux -v sayac-android-anahtar:/root/.android \
  -w /is/ornek_uygulama ghcr.io/cirruslabs/flutter:3.38.5 \
  flutter build apk --release --target-platform android-arm64
```

- Adlandırılmış Docker birimleri indirilen paketleri ve NDK'yı saklar; `sayac-android-anahtar` imza
  anahtarını saklar (bu birim olmadan her derleme yeni anahtar üretir ve uygulama telefondakinin üstüne
  kurulamaz).
- Windows PowerShell'de `"$PWD:/is"` yerine `"${PWD}:/is"`, satır sonu `\` yerine `` ` ``; Git Bash'te
  `MSYS_NO_PATHCONV=1` gerekir.
- Testler: aynı komutta `-w /is/sayac_okuma_hatti` ve `flutter test`; `flutter analyze` iki klasörde de.

## Telefon hattı = sunucu hattı mı?

Kesme ve kırmızı sınır kodu Dart'a satır satır aktarıldı; OpenCV'nin kullanılan işlemleri (`resize`,
`warpAffine`, `cvtColor`) aynı tam sayı hesabıyla yeniden yazıldı. Eşdeğerlik üç adımda ölçülür:

```bash
python araclar/esdeger/hazirla.py veri/etiketli --cikti degerlendirme/esdeger      # Python referansı
(cd mobil/sayac_okuma_hatti && dart run tool/esdeger.dart ../../degerlendirme/esdeger)
python araclar/esdeger/karsilastir.py degerlendirme/esdeger
```

Sonuç (834 fotoğraf): tambur boyutu 833/833 aynı, kırmızı sınır 833/833'te ≤2 px; tam doğru endeks
Python 795, Dart 791 ([OLCUMLER.md](OLCUMLER.md)).

## Saha entegrasyonu önerileri

- Okuyucuyu uygulama boyunca **bir kez** yükleyin; arka plandan dönüşte yeniden yüklenmemesi için Flutter
  motorunu `Application` sınıfında önbelleğe alın (örnek: `ornek_uygulama/android/.../SayacUygulamasi.kt`).
- Okunan endeksi saha okuyucusuna **gösterip onaylatın**; önceki endeksten küçük olmaması, hane sayısının
  sayaç tipine uyması gibi kuralları uygulamada denetleyin.
- Pilin en büyük tüketicisi açık kalan kameradır: endeks kesinleşince kare akışını ve önizlemeyi durdurun
  ([HAT.md](../mobil/sayac_okuma_hatti/doc/HAT.md) § 8).
- Okuma kayıtları (Doğru / Yanlış) yeniden eğitim için en değerli veridir: `araclar/telefon_kayitlari.py`.
