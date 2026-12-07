# Modeller

Paket iki model kullanır (isteğe bağlı üçüncüsüyle). Modeller pakete gömülü değildir: GitHub Releases'ten
indirilir (`python modeller/indir.py --mobil`, depo kökünde) ve uygulamanın varlıklarına (assets) konur.
SHA-256 özetleri depodaki `modeller/SHA256SUMS` dosyasındadır; model kartları `modeller/README.md`'de.

Modeller sahada çekilmiş sayaç fotoğraflarıyla eğitildi; fotoğraflar kişisel veri içerebildiği için
yayımlanmaz. Kendi verinizle yeniden eğitilen modeller **aynı dosya adları ve aynı biçimle** dışa aktarılırsa
uygulamada yalnızca dosyalar değişir, kod değişmez (bkz. § Model güncelleme).

## 1. `tambur_yolo.tflite`: tambur bulucu

| | |
|---|---|
| Ne yapar | Görüntüde sayacın tamburunu eğik kutu (OBB) olarak bulur |
| Mimari | YOLO11s-OBB (Ultralytics) |
| Sürüm | `obb_v2`, 1024 girdiyle eğitildi, 640 girdiyle dışa aktarıldı (yeniden eğitim yok) |
| Biçim | LiteRT (TFLite), fp32, ~39 MB |
| Çalıştırıcı | `tflite_flutter` 0.12.1 (LiteRT 1.4.0), GPU delegesi; olmazsa CPU |

**Girdi:** `[1, 3, H, W]` float32, kanal önce (NCHW), RGB, 0–1 aralığında. H (boy) ve W (en) modelden okunur
(bugün 640 × 640; canlı şerit modeli 640 en × 384 boy). Görüntü oranı korunarak W×H'ye sığdırılır, boşluk gri
(114/255) ile doldurulur ve ortalanır (Ultralytics LetterBox; `tambur.dart` `yoloGirdisi`).

**Çıktı:** `[1, R, N]` float32. N aday kutu (640×640'ta 8400, 640×384'te 5040). R satır:

| Satır | Anlamı |
|---|---|
| 0–3 | merkez x, merkez y, en, boy: x ve en girdinin enine (W), y ve boy boyuna (H) bölünmüş (0–1) |
| 4 … R−2 | her sınıfın güveni (0–1). **Sınıf 0 = tambur.** `obb_v2`'de sınıf 1 = barkod (kullanılmaz) |
| R−1 | kutunun açısı (radyan) |

`obb_v2`'de R = 7 (2 sınıf). Tek sınıflı bir modelde R = 6; kod R'yi modelden okur. Çıktıda NMS yoktur;
paket en güvenli tek tamburu alır (eşik 0,50).

### 1b. `tambur_yolo_serit.tflite` (isteğe bağlı): canlı şerit için dikdörtgen girdi

Aynı model (aynı ağırlıklar), **640 en × 384 boy** girdiyle dışa aktarıldı (`imgsz=[384, 640]`; yeniden eğitim
yok). Canlı moddaki yatay şerit (en/boy ≈ 1,67) 640×640 girdide ~%40 gri dolguyla okunuyordu; bu modelde
dolgu yok, hesap ~%40 az. Yalnızca `kareOku` için: `SayacOkuyucu.yukle(seritYoloVarlik: ...)`. Verilmezse
şerit de `tambur_yolo.tflite` ile okunur. Ölçüm: [OLCUMLER.md](OLCUMLER.md). Açılışa kendi GPU hazırlık
süresini ekler; saha akışında YOLO'ya yalnızca şerit gidecekse tek model olarak yalnızca bu kullanılabilir.

## 2. `rakam_ocr.onnx`: rakam okuyucu

| | |
|---|---|
| Ne yapar | Kırmızının solundaki kırpıntıdaki rakamları okur |
| Mimari | PaddleOCR PP-OCRv6 small metin tanıma (CTC) |
| Sürüm | Hattın ürettiği tambur kırpıntılarıyla ince ayar yapıldı (`egitim/ocr/`) |
| Biçim | ONNX (opset 11), fp32, ~21 MB |
| Çalıştırıcı | `onnxruntime` 1.4.1, işlemci (4 çekirdek) |

Özgün model her adımda ~18 700 karakterin olasılığını verir. Yalnızca rakam okuduğumuz için modelin sonuna
bir seçim düğümü (Gather) eklendi: çıktı yalnızca boş + 10 rakam. Olasılıklar softmax'tan sonra seçildiği
için okuma, bütün karakterlerle "yalnızca rakam" çözmeyle aynıdır.

**Girdi:** `[1, 3, 48, W]` float32, NCHW, RGB, `piksel / 127,5 − 1` (−1..1). Boy 48'e ölçeklenir, oran
korunur, W = ⌈48 × en / boy⌉ (en çok 3200). Girdinin adı modelden okunur (bugün `x`).

**Çıktı:** `[1, T, 11]` float32 olasılık (softmax sonrası). T zaman adımı (≈ W / 8). Sınıf 0 = boş (CTC
blank), sınıf 1…10 = `'0'`…`'9'`.

**Çözme (CTC, `ocr.dart` `ctcCoz`):** her adımda en olası sınıf alınır; boşlar ve art arda tekrarlar atılır
(araya boş girince tekrar eden rakam kalır: `0 0 _ 0` → `00`). Güven = okunan rakamların olasılık ortalaması.

## 3. Biçim denetimi

`SayacOkuyucu.yukle()` modelleri açarken biçimi denetler ve uymayan modelde açık bir hata verir:

- YOLO girdisi `[1, 3, H, W]` değilse (ör. NHWC dışa aktarım) → `girdi [1, 3, boy, en] olmalı`
- YOLO çıktısı `[1, ≥6, N]` değilse → `çıktı [1, 4+sınıf+1, N] olmalı`
- OCR çıktısı 11 sınıf değilse → `çıktı [1, adım, 11] olmalı`

## 4. Model güncelleme (yeni model geldiğinde)

1. Yeni `tambur_yolo.tflite` ve `rakam_ocr.onnx`'i eskilerinin yerine koyun.
2. Dosyaların SHA-256'sını yayımlanan özetle karşılaştırın (`modeller/SHA256SUMS`;
   PowerShell: `Get-FileHash dosya -Algorithm SHA256`, Linux/macOS: `sha256sum dosya`).
3. Uygulamayı açın; `okuyucu.bilgi`'de YOLO'nun girdi boyunu ve sınıf sayısını görün.
4. Örnek uygulamayla birkaç sayaç okuyun.

Model değişikliği sonuçları (doğruluk, süre) değiştirebilir; yeni modeli kendi etiketli fotoğraflarınızla
ölçün (`araclar/degerlendir.py`).

## 5. Modeller nasıl üretiliyor

Ayrıntı: depodaki `egitim/yolo/README.md` ve `egitim/ocr/README.md`.

- YOLO: Ultralytics ile eğitilir, `export(format="litert", imgsz=640)` ile fp32 LiteRT'ye çevrilir; şerit modeli
  `imgsz=[384, 640]` ile (boyutlar 32'nin katı).
- OCR: PaddleOCR ile ince ayar, ONNX'e çevrilir, sonuna yalnızca-rakam seçimi eklenir.
- 8 bit nicemlenmiş (w8a32, ~10 MB) YOLO denendi ama telefonda çalışmadı ([BILINEN_SORUNLAR.md](BILINEN_SORUNLAR.md)).
