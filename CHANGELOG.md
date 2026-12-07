# Değişiklikler

Biçim [Keep a Changelog](https://keepachangelog.com/tr-TR/1.1.0/)'a, sürüm numaraları
[Anlamsal Sürümleme](https://semver.org/lang/tr/)'ye uyar.

## [Yayımlanmamış]

### Değişti
- OCR güven eşiği varsayılan **0,85** (sunucu, `sayac-oku`, `degerlendir.py`, mobil paket). Saha setinde 3 yanlışı
  engelledi, doğru kaybı olmadı. Kapatmak için `OCR_EN_AZ_GUVEN=0` / `ocrEnAzGuven: 0`.
- README İngilizce; Türkçesi `README_TR.md`. Beş örnek okuma görseli eklendi.

## [1.0.0] — ilk açık kaynak sürüm

Projenin iç geliştirmesinde (sunucu v1.3 – v2.7, mobil paket 0.1 – 0.2) olgunlaşan hat, temizlenip yeniden
düzenlenerek yayımlandı.

### Hat
- YOLO11s-OBB tambur bulucu → paysız düz kesme → kırmızı (ondalık) sınır → kırmızının solu → JPEG 95 →
  rakam OCR'ı. Endeks = kırmızının solundaki bütün haneler.
- Kırmızı sınır "karma": önce göreli (Lab a\*), bulamazsa mutlak (HSV, canlı / soluk). Ölçüm: 788 → 809 / 834.
- Emin değilse null + uyarı: `tambur_bulunamadi`, `ondalik_alan_bulunamadi`, `endeks_okunamadi`,
  isteğe bağlı `dusuk_ocr_guveni`.

### Sunucu (`sunucu/`)
- Python paketi `sayac_okuma`; servis ve araçlar aynı hat kodunu kullanır (`hat.py`).
- Yeni varsayılan OCR motoru `onnx`: ince ayarlı PP-OCRv6 small, işlemcide, GPU gerektirmez. PaddleOCR-VL
  (vLLM) `OCR_MOTORU=vllm` ile seçilebilir (`compose.vllm.yaml`).
- Yeni `sayac-oku` komutu (sunucusuz okuma, `--kaydet` ile inceleme görüntüleri).
- Yeni `OCR_EN_AZ_GUVEN` ayarı (1.0.0'da varsayılan kapalı).
- CORS varsayılan kapalı (önceki iç sürümde her kaynak açıktı). Anahtar denetimi açılışta yapılır.
- Kabul kontrolü (8 eşzamanlı istek, 503 + `Retry-After`), 6 sn süre sınırı (504).

### Mobil (`mobil/`)
- `sayac_okuma_hatti` 1.0.0: cihazda internetsiz okuma (LiteRT GPU + ONNX Runtime), canlı kamera karesi,
  dikdörtgen şerit modeli, pil ölçümü. Android paket adı `io.github.ksglmehmet.sayac_okuma_hatti`.
- Örnek uygulama: fotoğraf / canlı okuma, okuma kayıtları (Doğru / Yanlış), pil ölçümü.

### Eğitim ve araçlar
- `egitim/yolo/`: eğitim, LiteRT dışa aktarma (640, 640×384), `.pt` temizleme (`agirlik_temizle.py`).
- `egitim/ocr/`: kırpıntı üretme, sızıntısız ince ayar, "yalnızca rakam" ONNX.
- `araclar/`: doğruluk ölçümü (yerel / servis), yük testi, Python ↔ Dart eşdeğerliği, telefon kayıtları.

### Modeller (Releases)
- `tambur_obb.pt`, `tambur_yolo.tflite`, `tambur_yolo_serit.tflite`, `rakam_ocr.onnx`.

### Kaldırılanlar (iç sürümlere göre)
- Kural tabanlı eski hat (tam fotoğrafı görsel dil modeliyle okuyup endeksi kurallarla seçme, ikinci okuma,
  hakem okuması, kalite kapısı) ve barkod okuma. Gerekçeler: [docs/TASARIM_KARARLARI.md](docs/TASARIM_KARARLARI.md).
