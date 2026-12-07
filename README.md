# Natural Gas Meter Reading

🇬🇧 **English** · 🇹🇷 [Türkçe](README_TR.md)

[![License: AGPL-3.0](https://img.shields.io/badge/license-AGPL--3.0-blue.svg)](LICENSE)
![Python](https://img.shields.io/badge/python-3.11%2B-3776ab)
![Flutter](https://img.shields.io/badge/flutter-3.38%2B-02569b)

Reads the **index** (consumption in m³) of mechanical natural gas meters from a photo. Runs offline on the
field worker's handheld device or as an HTTP service on a server.

![Example: YOLO finds the drum, the red boundary is found from colour, index 048765](docs/gorseller/ornek_1.jpg)

*Real field photos. Barcodes are hidden and photos are cropped to the meter face. More examples [below](#examples).*

## Why?

A meter reader scans the meter's barcode, reads the index by eye and types it in. This is slow and
error-prone. Our goal is to read the index automatically from the same photo. One rule drives the design:
**if we are not sure, we don't guess.** A wrong index means a wrong bill. A missing index just means the
reader types it in. So the pipeline returns `null` with a reason whenever it is unsure.

## How it works

```mermaid
flowchart LR
  A[Photo] --> B[YOLO OBB<br/>find the drum] --> C[Deskew & crop] --> D[Red boundary<br/>from colour] --> E[OCR<br/>digits only] --> F[Index]
```

1. **Find the drum:** YOLO11s-OBB finds the digit wheels as a rotated box. The box is deskewed and cropped
   without padding.
2. **Separate the decimals:** the start of the red (decimal) area is found from pixel colour (Lab a\*, then
   HSV).
3. **Read:** only the part left of the red area is read. All digits read are the index (5 on G4 meters,
   6–7 on G16). If OCR confidence is below 0.85, no index is returned.

## How the project evolved

| Stage | What we did | Why we moved on |
|---|---|---|
| **1. Server, rule-based** | A large vision-language model (PaddleOCR-VL, GPU) read the whole photo; rules picked the index | Serial and phone numbers were mistaken for the index. Every new meter type needed a new rule |
| **2. Server, YOLO pipeline** | First find the drum with YOLO, then read only the drum. No second reading, no rules | Reading became simpler and more reliable |
| **3. Mobile** | Moved the pipeline into a Flutter package. Fine-tuned a small OCR model on our own crops | The server had to move every photo over the network and needed GPU capacity for hundreds of concurrent requests. On the device that load is gone. The fine-tuned small model read more accurately than the large one |
| **4. Open source** | Published the code, docs and models | Ultralytics YOLO is AGPL-3.0 licensed |

The mobile and server pipelines use the same models. The cropping and red-boundary code is identical line
by line in Python and Dart; equivalence was verified by measurement.

## Examples

Different meter types and conditions: red frame, red background, a dark photo with faded red, a prepaid electronic meter.

<table>
<tr><td><img src="docs/gorseller/ornek_2.jpg" alt="Index 01483" width="420"></td><td><img src="docs/gorseller/ornek_3.jpg" alt="Index 20345" width="420"></td></tr>
<tr><td><img src="docs/gorseller/ornek_4.jpg" alt="Index 00395, dark photo" width="420"></td><td><img src="docs/gorseller/ornek_5.jpg" alt="Index 22104, prepaid meter" width="420"></td></tr>
</table>

## Technologies

| Layer | Technology |
|---|---|
| Drum detection | Ultralytics YOLO11s-OBB (PyTorch); LiteRT (GPU) on mobile |
| Image processing | OpenCV (server), a pure-Dart port of the same operations (mobile) |
| Digit reading | PaddleOCR PP-OCRv6 small, fine-tuned, ONNX Runtime. Optional PaddleOCR-VL (vLLM) |
| Server | Python, FastAPI, Docker |
| Mobile | Flutter, Kotlin (Android) |

## Results

A field set that was never used for training, 146 photos taken in the field:

| Metric | Value |
|---|---|
| Exact index (all digits) | **93.8 %** |
| Returned indices that are correct (with confidence threshold) | 93.2 % |
| OCR: fine-tuned small model vs PaddleOCR-VL | 89.0 % vs 82.4 % (same crops) |
| Time | ~0.25 s on a server (no GPU), ~0.45 s on a phone |

Details (Turkish): [docs/OLCUMLER.md](docs/OLCUMLER.md)

## Quick start

Models are on the [Releases](https://github.com/ksglmehmet/Dogalgaz_Sayac_Okuma_Projesi/releases) page:

```bash
python modeller/indir.py --sunucu
```

**Command line:**

```bash
pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu
pip install -e "sunucu[yerel]"
sayac-oku meter.jpg
```

**HTTP service:**

```bash
cd sunucu && cp env.example .env          # put SAYAC_API_KEY in .env
docker compose up -d --build
curl -F foto=@meter.jpg -H "Authorization: Bearer <key>" http://localhost:30002/sayac-oku
```

**Mobile:** [docs/MOBIL.md](docs/MOBIL.md)

## Repository layout

```
sunucu/     Python package: reading pipeline, HTTP service, CLI, tests, Docker
mobil/      Flutter package (sayac_okuma_hatti) and example app
egitim/     Training the YOLO and OCR models on your own data
araclar/    Accuracy evaluation, load test, Python ↔ Dart equivalence
modeller/   Model cards and download script (files are on Releases)
docs/       Documentation
```

Code comments and documentation are in Turkish. **Docs:** [Architecture](docs/MIMARI.md) ·
[Design decisions](docs/TASARIM_KARARLARI.md) · [Setup](docs/KURULUM.md) · [API](docs/API.md) ·
[Mobile](docs/MOBIL.md) · [Data and privacy](docs/VERI_VE_GIZLILIK.md)

## Data

Training photos are not published because they may contain personal data: meter serial numbers,
barcodes, addresses. Only the trained models and the five examples above are shared. Please don't attach
real meter photos when reporting issues.

## License

[AGPL-3.0](LICENSE). The drum model was trained with [Ultralytics YOLO](https://github.com/ultralytics/ultralytics).
If you distribute a modified version or offer it over a network, you must share its source code too.
Details (Turkish): [docs/LISANS_NOTLARI.md](docs/LISANS_NOTLARI.md)
