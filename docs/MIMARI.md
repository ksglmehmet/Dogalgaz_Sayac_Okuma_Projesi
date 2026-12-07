# Mimari

## Okuma hattı

Aynı hat iki yerde çalışır: sunucuda (Python) ve telefonda (Dart). Kesme ve kırmızı sınır kodu iki tarafta
satır satır aynıdır; modeller aynı ağırlıklardır.

```mermaid
flowchart LR
  A["Fotoğraf / kamera karesi"] --> B["YOLO OBB<br/>tamburu bul (eğik kutu)"]
  B -->|güven < 0,50| X1["null<br/>tambur_bulunamadi"]
  B --> C["Tamburu düz kes<br/>(paysız, uzun kenar yatay)"]
  C --> D["Kırmızı sınır<br/>renkten: Lab a*, sonra HSV"]
  D -->|bulunamadı| X2["null<br/>ondalik_alan_bulunamadi"]
  D --> E["Kırmızının solu<br/>(ters ise 180° çevir)"]
  E --> F["JPEG 95"]
  F --> G["OCR<br/>yalnızca rakam"]
  G -->|rakam yok| X3["null<br/>endeks_okunamadi"]
  G --> H["endeks<br/>(bütün rakamlar)"]
```

Örnek: G16 sayaç, tambur `015595|12` (kırmızı `12`) → kırmızının solu `015595` → endeks `015595`.

## Bileşenler

```mermaid
flowchart TB
  subgraph Telefon["El terminali / telefon (internetsiz)"]
    APP["Saha uygulaması (Flutter)"] --> PKG["sayac_okuma_hatti paketi"]
    PKG --> LRT["LiteRT · tambur_yolo.tflite (GPU)"]
    PKG --> ORT1["ONNX Runtime · rakam_ocr.onnx"]
    PKG --> KT["Android kodek (JPEG, EXIF)"]
  end
  subgraph Sunucu["Sunucu (Docker)"]
    API["FastAPI · POST /sayac-oku"] --> HAT["sayac_okuma.hat"]
    HAT --> YOLO["Ultralytics · tambur_obb.pt (işlemci)"]
    HAT --> OCRSEC{"OCR_MOTORU"}
    OCRSEC -->|onnx| ORT2["ONNX Runtime · rakam_ocr.onnx"]
    OCRSEC -->|vllm| VLLM["vLLM · PaddleOCR-VL-1.6 (GPU)"]
  end
  CLI["sayac-oku (komut satırı)"] --> HAT
  IST["İstemci (curl, uygulama)"] -->|"foto + Bearer anahtar"| API
```

## İstek akışı (sunucu)

```mermaid
sequenceDiagram
  participant I as İstemci
  participant A as API (FastAPI)
  participant H as Hat (iş parçacığı)
  participant O as OCR
  I->>A: POST /sayac-oku (foto, Bearer)
  A->>A: anahtar (401) · dosya kontrolü (400/413)
  A->>A: kabul kapısı: en çok 8 istek, 1 sn bekle (yoksa 503)
  A->>H: tambur_hazirla: EXIF → YOLO → kes → kırmızı sınır
  H-->>A: kırmızının solu (JPEG 95) ya da uyarı
  A->>O: tek okuma
  O-->>A: rakamlar (+ güven)
  A-->>I: {endeks, uyari, sure_sn, adimlar}
  Note over A: 6 sn içinde bitmezse 504; OCR'a ulaşılamazsa 502
```

## Kod yapısı

| Yol | Ne |
|---|---|
| `sunucu/sayac_okuma/tambur.py` | Modelsiz görüntü işleri: fotoğraf açma (EXIF), eğik kutuyu düz kesme, kırmızı sınır (göreli + mutlak), JPEG |
| `sunucu/sayac_okuma/yolo.py` | Ultralytics YOLO OBB sarmalayıcısı, en güvenli tamburu seçme |
| `sunucu/sayac_okuma/ocr.py` | OCR motorları: `RakamOcr` (ONNX, ön işleme + CTC), `VllmOcr` (PaddleOCR-VL) |
| `sunucu/sayac_okuma/hat.py` | Hattın adımları ve kararı; servis ve araçların ortak kodu; `Okuyucu` (sunucusuz) |
| `sunucu/sayac_okuma/api.py` | HTTP servisi: anahtar, dosya kontrolü, kabul kapısı, süre sınırı |
| `sunucu/sayac_okuma/cli.py` | `sayac-oku` komutu |
| `mobil/sayac_okuma_hatti/lib/src/hat/` | Aynı hattın saf Dart karşılığı (`tambur.dart`, `ocr.dart`, `goruntu.dart` = OpenCV işlemlerinin tam sayı kopyası, `yuv.dart` = kamera karesi) |
| `mobil/sayac_okuma_hatti/lib/src/okuyucu.dart` | Modelleri arka plan isolate'inde yükler ve çalıştırır (GPU, olmazsa CPU) |
| `egitim/` | YOLO ve OCR eğitimi, dışa aktarma, ağırlık temizleme |
| `araclar/` | Doğruluk ölçümü, yük testi, Python ↔ Dart eşdeğerliği, telefon kayıtları |

## Modellerin yaşam döngüsü

```mermaid
flowchart LR
  F["Etiketli saha fotoğrafları<br/>(yayımlanmaz)"] --> Y["egitim/yolo/egit.py"]
  Y --> PT["best.pt"]
  PT --> T["agirlik_temizle.py"] --> PT2["tambur_obb.pt"]
  PT2 --> DA["disa_aktar.py"] --> TF["tambur_yolo.tflite<br/>tambur_yolo_serit.tflite"]
  PT2 --> K["egitim/ocr/kirpinti_uret.py"] --> IA["ince_ayar.py"] --> RO["rakam_onnx.py"] --> ON["rakam_ocr.onnx"]
  PT2 & ON --> REL["GitHub Releases<br/>+ SHA256SUMS"]
  TF --> REL
  REL --> S["sunucu (modeller/ salt okunur)"]
  REL --> M["mobil (assets/modeller/)"]
  S & M --> OL["araclar/degerlendir.py<br/>sınav setiyle ölç"]
```

Yeni model **aynı dosya adı ve biçimle** gelirse sunucuda yalnızca dosya değişir (`docker compose restart`),
mobilde yalnızca varlık dosyası değişir; kod değişmez.
