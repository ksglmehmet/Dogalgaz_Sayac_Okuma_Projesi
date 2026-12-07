# Okuma hattı: ne okunuyor, nasıl okunuyor, neden böyle

## 1. Alan bilgisi

Doğalgaz sayacının ön yüzünde dönen rakam çarklarından oluşan bir **tambur** vardır. Tamburun sağ ucundaki
rakamlar **kırmızı** bir alanın içindedir: bunlar ondalık kısımdır (m³'ün küsuratı) ve faturaya girmez.

**Endeks** = kırmızının solundaki bütün rakamlar.

| Sayaç | Endeks hanesi | Örnek |
|---|---|---|
| G4 (ev tipi) | 5 | `01234` |
| G16 | 6–7 | `0123456` |

Baştaki sıfırlar endeksin parçasıdır ve atılmaz. Çarklar dönerken iki rakamın arasında kalabilir (yarım
rakam); bu durumda okuma hatası en çok burada olur.

Tipik saha akışı: okuyucu el terminaliyle sayacın barkodunu okutur, sistem aboneliği bulur, endeks ekranı
açılır ve endeks elle girilir. Bu paket endeksi aynı kareden okuyup ekrana yazmak için tasarlandı.

## 2. Hat

```mermaid
flowchart LR
  A[Fotoğraf / kamera karesi] --> B[YOLO: tamburu bul<br/>eğik kutu]
  B --> C[Tamburu düz kes]
  C --> D[Kırmızı sınırı bul<br/>renkten: Lab a*, sonra HSV]
  D --> E[Kırmızının solunu kes]
  E --> F[JPEG 95]
  F --> G[OCR: yalnızca rakam]
  G --> H[endeks]
```

| Adım | Kod | Ne yapar | Tipik süre* |
|---|---|---|---|
| Fotoğrafı açma | `yerel_kodek.dart` → `Kodek.kt` | JPEG'i Android'in çözücüsüyle açar, EXIF yönünü uygular | 89 ms |
| YOLO girdisi | `tambur.dart` `yoloGirdisi` | Oranı koruyarak 640×640'a sığdırır, boşluğu griyle (114) doldurur (letterbox) | 33 ms |
| YOLO | `okuyucu.dart` `_Yolo` | Tamburun eğik kutusunu (merkez, en, boy, açı) bulur; GPU, olmazsa CPU | 175 ms |
| Kesme + kırmızı sınır | `tambur.dart` | Kutuyu döndürüp düz keser (uzun kenar yatay); kırmızının başladığı sütunu bulur | 25 ms |
| JPEG 95 + OCR girdisi | `Kodek.kt`, `ocr.dart` | Kırmızının solunu JPEG 95'ten geçirir, boyu 48 piksele ölçekler | 20 ms |
| OCR | `okuyucu.dart`, `ocr.dart` `ctcCoz` | Rakamları okur (CTC çözme, yalnızca 0–9) | 110 ms |
| **Toplam** | | | **454 ms** |

\* Redmi Note 10S, 1200×1600 fotoğraf, YOLO GPU'da (2026-11-23). Canlı modda bir okuma ~490 ms.

### Tambur seçimi

YOLO her aday kutu için bir güven verir. Sınıf 0 (tambur) güveni en yüksek **tek** kutu alınır; güven
0,50'nin altındaysa `tambur_bulunamadi`. Tek kutu alındığı için NMS (çakışan kutuları eleme) gerekmez.

### Kırmızı sınır

İki yöntem art arda denenir (`kirmiziSinir`):

1. **Göreli** (`kirmiziSinirGoreli`, `tur: göreli`): her sütunun ortalama a* değeri (Lab renk uzayında
   yeşil − / kırmızı + ekseni; siyah rakam ve gölge pikselleri sayılmaz) tamburun en az kırmızı
   sütunlarına göre ölçülür (%10 ve %90 yüzdelikleri arasında 0–1'e ölçeklenir). Mavi/yeşil ton, beyaz
   dengesi ya da soluk renk bütün tamburu birlikte kaydırdığı için sabit eşikten dayanıklıdır. İki alan
   arasındaki a* farkı 6'dan küçükse kırmızı yok sayılır.
2. **Mutlak** (`kirmiziSinirMutlak`, ilk yöntem): sütundaki "kırmızı" piksel oranı (OpenCV HSV: ton
   ≤12 ya da ≥160, doygunluk ve parlaklık eşiğin üstünde); önce canlı kırmızı (doygunluk ≥100), bulunamazsa
   soluk kırmızı (≥40). Göreli yöntem bulamazsa kullanılır (ör. siyah zeminli tamburda canlı kırmızı).

İki yöntemde de kırmızılığın soldan sağa en çok arttığı yer sınırdır. Ölçüm (834 etiketli fotoğraf, OCR
doğruluğu; [OLCUMLER.md](OLCUMLER.md)): yalnız mutlak 788, karma 809. Kırmızı solda çıkarsa tambur ters (180°)
kesilmiş demektir; çevrilir. Kesim sınırın 2 piksel solundan yapılır (kırmızı çerçeve OCR'a girmesin).
Kırmızı hiç bulunamazsa `ondalik_alan_bulunamadi` döner ve OCR çalıştırılmaz: kırmızısız bir tamburda
nerenin endeks olduğu bilinemez.

### Neden JPEG 95?

Sunucuda (`sunucu/sayac_okuma/tambur.py` `jpeg()`) kırpıntı OCR'a JPEG 95 olarak gidiyor ve OCR modeli bu JPEG kırpıntılarla eğitildi. Cihazda da
aynı sıkıştırma izi olsun diye kırpıntı JPEG 95'ten geçirilir. Saf Dart JPEG kodlayıcısı ölçümde 834
fotoğrafta 5 okumayı bozdu; bu yüzden işi Android'in kendi kütüphanesi (libjpeg-turbo, sunucudaki
OpenCV/PIL ile aynı aile) yapar.

### Neden OpenCV'nin tam sayı hesabı Dart'ta yeniden yazıldı?

Kesme ve kırmızı sınır sunucuda OpenCV ile yapılıyor. Cihazda aynı pikselleri üretmek için OpenCV'nin
kullanılan işlemleri (`resize` INTER_LINEAR, `warpAffine`, `cvtColor BGR2HSV`) aynı sabit noktalı hesapla
Dart'a aktarıldı (`goruntu.dart`). Sonuç (834 etiketli fotoğraf, 2026-11-23): kesilen tambur boyutu 833/833
aynı, kırmızı sınır 691/833 aynı ve 824/833'te ≤2 piksel farklı; doğru okunan endeks Python hattında 776,
Dart hattında 775. Karma kırmızı sınırla yeniden (2026-11-24; Lab çevirmesi kayan noktalı, OpenCV'den ±1): yöntem (`tur`)
833/833 aynı, sınır 768/833 aynı ve 833/833'te ≤2 piksel farklı; doğru okunan endeks Python 795, Dart 791
(saha 128 / 125).

## 3. Canlı okuma (örnek uygulamadaki yöntem)

Elde tutulan telefonda iki sorun var: el titrer (bulanık kare) ve kullanıcı YOLO'nun çerçevesini beklerse
gecikme yüzünden tamburu hedefleyemez. Yöntem:

1. **Sabit hedef şerit:** ekranın ortasında bir bant (karenin boyunun %33–%67'si). Kullanıcı tamburu oraya
   getirir; hedefleme YOLO'yu beklemez.
2. **En net kare:** kamera saniyede 30 kare verir. Her karenin şerit netliği ölçülür (`netlik`: parlaklıkta
   Laplace varyansı, 1–3 ms) ve o ana kadarki en neti saklanır. Seçim okuma sürerken de devam eder:
   okuyucu boşalır boşalmaz biriken adayların en neti beklemeden gönderilir. Böylece bir döngü yaklaşık bir
   okuma süresi kadardır ve 30 kare/sn'de her okuma ~15 aday içinden seçilir. En neti bile bulanıksa
   (görülen en yüksek netliğin %35'inin altı) YOLO hiç çalıştırılmaz.

   Kare hızı YOLO'yu hızlandırmaz; aday sayısını ve pozlamayı değiştirir. 30 kare/sn'de kamera bir kareyi
   en çok ~33 ms, 15'te ~66 ms pozlayabilir; loş ortamda uzun pozlama el titremesini bulanıklığa çevirir.
   Örnek uygulamada 30 ↔ 15 düğmesi ve ölçüm satırı (kameranın gerçek kare hızı, döngü süresi, aday sayısı,
   kesinleşme süresi) vardır; seçim pil ve kesinleşme ölçümüyle yapılacak ([OLCUMLER.md](OLCUMLER.md)).
3. **Yalnızca şerit okunur:** bütün kare yerine şerit RGB'ye çevrilir ve YOLO'ya verilir. İş azalır,
   tambur girdide daha büyük görünür.
4. **Kesinleşme:** son 5 okumanın 3'ü aynı endeksi verince sonuç kesinleşir, telefon titrer, kamera akışı ve
   önizleme durur.
5. **Boşta durma:** 15 saniye tambur bulunamazsa kamera akışı ve önizleme durur; ekrana dokununca sürer.

Bu bir ekran kararıdır, pakette zorunlu değildir. Barkod anındaki tek kareyle okumak da mümkündür
(`fotografOku` ya da `kareOku`); birkaç kareyi oylamak tek kareden daha güvenilirdir.

## 4. Arka plan işçisi

Modeller ayrı bir Dart isolate'inde (arka plan iş parçacığı) yüklenir ve çalışır; ekran ve kamera
önizlemesi okuma sürerken donmaz. İstekler sırayla işlenir. Android kanalını (JPEG) işçiden kullanmak için
`BackgroundIsolateBinaryMessenger` kullanılır.

## 5. GPU

YOLO önce `GpuDelegateV2` ile (16 bit hesaba izin, en kısa süre önceliği) açılır. GPU'da açılamazsa ya da
çalışırken hata verirse işlemciye (4 çekirdek) geçilir; nedeni `bilgi`'de yazar. Redmi Note 10S'ta YOLO
işlemcide 1024 girdiyle 2401 ms, GPU'da 640 girdiyle 175 ms sürdü. GPU'nun ilk açılışı birkaç saniye sürer
(model GPU için derlenir). OCR (ONNX Runtime) işlemcide çalışır.

## 6. Sunucudaki servisle farkı

| | Sunucu (`sunucu/`) | Bu paket |
|---|---|---|
| YOLO | aynı model (`tambur_obb.pt`), 1024 girdi, işlemci | aynı model (`tambur_yolo.tflite`), 640 girdi, GPU |
| OCR | varsayılan: aynı ince ayarlı rakam modeli (ONNX); isteğe bağlı PaddleOCR-VL (vLLM, GPU) | ince ayarlı rakam modeli (ONNX Runtime) |
| Ağ | gerekir | gerekmez |
| Saha seti, tam doğru endeks | %93,8 (146 fotoğraf, ONNX OCR) · VL ile aynı kırpıntılarda %82,4 | %94,1 (136 fotoğraf, Python benzetimi, YOLO 640) |

Kesme ve kırmızı sınır iki tarafta aynı koddur (Python ↔ Dart, satır satır; eşdeğerlik: `araclar/esdeger/`).

## 7. Uygulama arka plana gidince

Android arka plandaki uygulamanın ekranını (Activity) kapatıp yeniden kurabilir. Flutter motoru ekrana
bağlıysa Dart tarafı (yüklü modeller) onunla ölür ve modeller yeniden yüklenir. Örnek uygulamada motor
`Application` sınıfında bir kez kurulup `FlutterEngineCache`'e konur, ekran bu motoru kullanır ve kapanınca
motoru öldürmez (`SayacUygulamasi.kt`, `MainActivity.kt`). Süreç tamamen öldürülürse (bellek darlığı)
modeller yine yüklenir. Kendi uygulamanızda da benzer bir düzen önerilir; okuyucu nerede tutulursa tutulsun,
uygulama ömrü boyunca bir kez yüklenmeli.

## 8. Pil

Pilin en büyük tüketicileri kameranın açık kalması (sensör, görüntü işleme, önizleme) ve ekrandır. Bir okuma
~0,5 sn hesap sürer ve sayaç başına bir kez yapılırsa küçük kalır. Öneriler:

- **Okuyucuyu bir kez yükleyin** (§ 7). GPU'nun model hazırlığı birkaç saniye sürer ve bir okumadan çok daha
  pahalıdır.
- **Kamerayı yalnızca gerektiği kadar açık tutun:** barkod okunup endeks kesinleşince kare akışını
  (`stopImageStream`) ve önizlemeyi (`pausePreview`) durdurun ya da kamerayı kapatın.
- **Kare hızı:** 15 kare/sn görüntü işlemeyi yarıya indirir ama loş ortamda bulanıklığı artırabilir ve aday
  sayısını azaltır (§ 3). Hangisinin seçileceği ölçümle belirlenecek; ölçülene kadar örnek uygulama 30 ile
  açılır (`CameraController(..., fps: 30)`).
- **Bulanık kareyi okumayın:** `netlik()` 1–3 ms sürer; yalnızca net kareyi `kareOku`'ya gönderin.
- **Tek kare yeterliyse tek kare:** barkod anındaki kareyi `fotografOku`/`kareOku` ile bir kez okuyun; oylama
  gerekiyorsa birkaç kare ile sınırlayın.
- **Fener** (flaş ışığı) yalnızca karanlıkta ve okuma sürerken açık olsun.
- Uygulama arka plana geçince kamerayı kapatın (örnek uygulama: `didChangeAppLifecycleState`).

Ölçüm: `pilDurumu()` pilden çekilen anlık akımı verir (şarj kablosu takılıyken anlamsızdır). Ölçümler:
[OLCUMLER.md](OLCUMLER.md).

