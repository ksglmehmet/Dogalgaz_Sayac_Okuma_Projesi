# sayac_okuma_hatti

Doğalgaz sayacının fotoğrafından ya da canlı kamera karesinden **endeksi cihazda, internetsiz** okuyan
Flutter paketi (yalnızca Android). Sunucudaki sayaç okuma servisinin (v2.7.0) aynı hattı cihazda çalışır:

```
görüntü → YOLO (tamburu bul) → tamburu düz kes → kırmızı (ondalık) sınırı bul → kırmızının solunu kes
        → OCR (yalnızca rakam) → endeks
```

Hattın ve alan bilgisinin anlatımı: [doc/HAT.md](doc/HAT.md). Modeller: [doc/MODELLER.md](doc/MODELLER.md).
Ölçümler: [doc/OLCUMLER.md](doc/OLCUMLER.md). Bilinen sorunlar: [doc/BILINEN_SORUNLAR.md](doc/BILINEN_SORUNLAR.md).

**Sınır:** paket yalnızca endeksi okur. Barkod okuma, sözleşme eşleşmesi, ekran ve endeksin kaydı
uygulamanındır.

## Kurulum

Paket pub.dev'de yayımlanmaz; depodan `path` ya da `git` bağımlılığıyla eklenir:

```yaml
dependencies:
  sayac_okuma_hatti:
    git:
      url: https://github.com/ksglmehmet/Dogalgaz_Sayac_Okuma_Projesi
      path: mobil/sayac_okuma_hatti
```

1. Paket klasörünü uygulamanın yanına koyun ve `pubspec.yaml`'a ekleyin:

   ```yaml
   dependencies:
     sayac_okuma_hatti:
       path: ../sayac_okuma_hatti
   ```

2. Modelleri indirin (depo kökünde `python modeller/indir.py --mobil`) ve uygulamanın varlıklarına koyun:

   ```yaml
   flutter:
     assets:
       - assets/modeller/tambur_yolo.tflite   # ~39 MB
       - assets/modeller/rakam_ocr.onnx       # ~21 MB
   ```

   Başka ad ya da yol kullanılırsa `SayacOkuyucu.yukle(yoloVarlik: ..., ocrVarlik: ...)` ile verilir.
   Canlı şerit için isteğe bağlı ikinci model (640×384, ~39 MB): `yukle(seritYoloVarlik:
   'assets/modeller/tambur_yolo_serit.tflite')`; `kareOku` onu kullanır ([doc/MODELLER.md](doc/MODELLER.md) § 1b).
   Modeller sonradan indirilecekse `SayacOkuyucu.baytlardanYukle(yoloBaytlari, ocrBaytlari)` kullanılır.

3. Android: `minSdk` en az 24. Paket `VIBRATE` iznini kendi ekler (yalnızca `titret()` için). Kamera izni
   uygulamanındır.

Gereken sürümler: Flutter 3.38+, Dart 3.10+. Bağımlılıklar: `tflite_flutter` 0.12.1 (LiteRT 1.4.0),
`onnxruntime` 1.4.1, `image`, `ffi`.

## Kullanım

### 1. Okuyucuyu bir kez yükleyin

```dart
import 'package:sayac_okuma_hatti/sayac_okuma_hatti.dart';

final okuyucu = await SayacOkuyucu.yukle(); // uygulama açılırken; orta sınıf bir telefonda GPU ile ~4 sn
print(okuyucu.bilgi);                        // ör. "YOLO 640, GPU (3927 ms, 2 sınıf) · OCR (… ms)"
```

Yükleme pahalıdır (modeller belleğe alınır, GPU modeli hazırlar). Her okumada değil, **uygulama boyunca
bir kez** yapılmalı. Uygulama arka plana gidip dönünce yeniden yüklenmemesi için örnek uygulamadaki motor
önbelleğine bakın (`../ornek_uygulama/android/.../SayacUygulamasi.kt`, ayrıntı [doc/HAT.md](doc/HAT.md) § 7).

### 2a. Fotoğraftan okuma (ör. barkod okunduğu anda çekilen kare, JPEG)

```dart
final sonuc = await okuyucu.fotografOku(jpegBaytlari);
if (sonuc.durum == OkumaDurumu.tamam) {
  print('${sonuc.endeks} (OCR güveni ${sonuc.ocrGuven})');
} else {
  print('okunamadı: ${sonuc.durum}'); // tambur_bulunamadi, ondalik_alan_bulunamadi, endeks_okunamadi, dusuk_ocr_guveni
}
```

JPEG'in EXIF yön bilgisi uygulanır. Sahadaki fotoğraflar 576×1024 civarı; 2048 pikselden büyük
fotoğrafları önceden küçültmek süreyi kısaltır (okumayı değiştirmez).

### 2b. Canlı kamera karesinden okuma (`camera` paketi)

```dart
// CameraController(..., imageFormatGroup: ImageFormatGroup.yuv420) ile startImageStream içinde:
void kareGeldi(CameraImage kare) {
  final p = kare.planes;
  final k = KameraKaresi(
    kare.width, kare.height,
    Uint8List.fromList(p[0].bytes), Uint8List.fromList(p[1].bytes), Uint8List.fromList(p[2].bytes), // kopya!
    p[0].bytesPerRow, p[1].bytesPerRow, p[1].bytesPerPixel ?? 1,
    kamera.description.sensorOrientation, // sensörün açısı (çoğu telefonda 90)
    seritUst: 0.33125, seritBoy: 0.3375,  // ekranın ortasındaki şerit (720×1280'de 720×432 = 640×384 oranı); bütün kare: 0 ve 1
  );
  okuyucu.kareOku(k).then((sonuc) { /* ... */ });
}
```

- Kamera baytları yalnızca geri çağırma sürerken geçerlidir; isolate'e gönderilecek karenin **kopyası**
  alınmalı (`Uint8List.fromList`).
- Okuma bir kare sürerken yeni kare göndermeyin (okuyucu istekleri sıraya koyar, kuyruk büyür).
- `netlik(kare)` karenin (şeridin) keskinliğini verir (1–3 ms). Örnek uygulama 8 kare içinden en netini
  okur ve son 5 okumanın 3'ü aynı çıkınca sonucu kesinleştirir: `../ornek_uygulama/lib/canli_ekran.dart`.
- Kare tek parça NV21 olarak geliyorsa (bazı barkod kütüphaneleri): `y = baytlar[0, en×boy)`,
  `v = baytlar[en×boy ...)`, `u = baytlar[en×boy+1 ...)`, `ySatir = uvSatir = en`, `uvPiksel = 2`
  (denenmedi).

### 3. Sonuç (`OkumaSonucu`)

| Alan | Anlamı |
|---|---|
| `endeks` | Okunan rakamlar, kırmızının solundaki **bütün** rakamlar (G4'te 5, G16'da 6–7 hane). Okunamadıysa `null` |
| `durum` | `OkumaDurumu.tamam`, `tamburBulunamadi`, `ondalikAlanBulunamadi`, `endeksOkunamadi`, `dusukOcrGuveni` (OCR güveni < `yukle(ocrEnAzGuven:)`, varsayılan 0,85) |
| `ocrGuven` | OCR'ın güveni (0–1): okunan rakamların olasılık ortalaması |
| `yoloGuven` | Tamburun YOLO güveni (0–1); 0,50'nin altı tambur sayılmaz |
| `sureMs` | Adım adım süreler (ms), `Toplam` dahil |
| `kose`, `fotoEn`, `fotoBoy` | Tambur kutusunun 4 köşesi (ekranda çerçeve çizmek için) |
| `tamburPng`, `kirpintiPng` | Düz tambur ve OCR'a giden parça; yalnızca `goruntuleriVer: true` ile (kanıt/inceleme için) |

Endeksin doğruluğunu uygulama kontrol etmez: önceki endeksten küçük olmamalı, hane sayısı sayaç tipine uymalı
gibi iş kuralları uygulamanındır. Saha setinde hattın doğruluğu %90 civarı ([doc/OLCUMLER.md](doc/OLCUMLER.md));
okuyucunun gözle onaylaması önerilir.

### 4. Pil

Pilin en büyük tüketicisi kameranın açık kalmasıdır; okuma (~0,5 sn hesap) küçük kalır. Öneriler:
[doc/HAT.md](doc/HAT.md) § 8. Ölçmek için `pilDurumu()` anlık akımı (mA) verir; örnek uygulamada ana
ekrandaki "Pil ölçümü" kartı bunu kullanır.

### 4b. Kareyi saklamak (isteğe bağlı)

`kareyiJpegYap(kare)` canlı kamera karesinin tamamını dik telefona göre döndürüp JPEG 95 yapar (YUV → RGB arka
planda, JPEG Android'in kodlayıcısıyla). `OkumaSonucu.kose` bu JPEG'in pikselindedir. Örnek uygulama bunu
okuma kayıtları (Doğru/Yanlış, eğitim verisi) için kullanır; dosyayı nereye yazacağınız uygulamanıza kalmış.

### 5. Kapatma

```dart
okuyucu.kapat(); // işçi isolate'i ve modellerin belleğini bırakır
```

## Paketin yapısı

| Yol | Ne yapar |
|---|---|
| `lib/sayac_okuma_hatti.dart` | Dışa açık yüz: `SayacOkuyucu`, `OkumaSonucu`, `OkumaDurumu`, `KameraKaresi`, `netlik`; isteğe bağlı `titret`, `pilDurumu`, `kareyiJpegYap` |
| `lib/src/okuyucu.dart` | Modelleri yükler (GPU, olmazsa CPU), arka plan işçisinde hattı çalıştırır, süreleri ölçer |
| `lib/src/hat/tambur.dart` | YOLO girdisi (letterbox), YOLO çıktısından tambur seçimi, tamburu kesme, kırmızı sınır |
| `lib/src/hat/ocr.dart` | OCR ön işleme (boy 48) ve CTC çözme (yalnızca rakam) |
| `lib/src/hat/goruntu.dart` | OpenCV'nin kullanılan işlemleri (resize, warpAffine, BGR2HSV) aynı tam sayı hesabıyla; BGR2LAB'ın L ve a*'ı (±1) |
| `lib/src/hat/yuv.dart` | Kamera karesi (YUV420) → RGB, döndürme, hedef şerit, netlik |
| `lib/src/hat/fotograf.dart` | PNG üretimi (sonuç görüntüleri) |
| `lib/src/yerel_kodek.dart` + `android/.../Kodek.kt` | Fotoğraf açma (EXIF) ve JPEG 95'i Android'in libjpeg-turbo'su yapar; titreşim |
| `lib/src/litert_hata.dart` | LiteRT'nin hata mesajlarını yakalar (yükleme hatasında `bilgi`'de görünür) |
| `test/` | Birim testleri (`flutter test`) |

`lib/src/hat/` Flutter'a bağlı değildir, saf Dart'tır. Kod bol açıklamalıdır (Türkçe).
Açıklamalardaki `sunucu/sayac_okuma/tambur.py` gibi atıflar aynı hattın Python karşılığına işaret eder (depo
kökünden). `tool/esdeger.dart` Python ↔ Dart eşdeğerlik sınamasının Dart yarısıdır (`araclar/esdeger/`).

## Test

```
flutter test       # birim testleri: HSV, Lab, kırmızı sınır, CTC, boyutlandırma, YUV çevirme, netlik, YOLO çıktısı çözme
flutter analyze
```

Uçtan uca deneme: `../ornek_uygulama` (fotoğraf çek, galeriden seç, canlı okuma; her okumada adım süreleri).
