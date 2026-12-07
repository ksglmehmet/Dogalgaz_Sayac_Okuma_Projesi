# sayac-okuma (Python paketi ve HTTP servisi)

Doğalgaz sayacı fotoğrafından endeksi okuyan hattın Python uygulaması: komut satırı (`sayac-oku`),
HTTP servisi (FastAPI) ve ölçüm araçlarının ortak kodu. Depo kökündeki
[README](https://github.com/ksglmehmet/Dogalgaz_Sayac_Okuma_Projesi#readme) projenin tamamını anlatır.

## Kurulum

```bash
pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu   # PyTorch (işlemci)
pip install -e ".[yerel]"            # komut satırı: YOLO + ONNX OCR
pip install -e ".[sunucu,yerel]"     # + HTTP servisi
pip install -e ".[test]"             # yalnızca testler (model gerekmez)
python ../modeller/indir.py --sunucu # modeller
```

## Kullanım

```bash
sayac-oku sayac.jpg --ayrinti                  # tek fotoğraf, adım adım
sayac-oku fotolar/ --json sonuc.jsonl          # klasör; her cevabı JSON satırı olarak yaz
sayac-oku sayac.jpg --kaydet inceleme/         # tamburu ve OCR'a giden parçayı PNG olarak yaz
```

```python
from sayac_okuma.hat import Okuyucu
okuyucu = Okuyucu("modeller/tambur_obb.pt", "modeller/rakam_ocr.onnx")
cevap, _ = okuyucu.oku(open("sayac.jpg", "rb").read())
print(cevap["endeks"], cevap["uyari"])
```

Servis (Docker): `cp env.example .env`, anahtarı yazın, `docker compose up -d --build`.
Ayrıntı: [docs/KURULUM.md](../docs/KURULUM.md), API: [docs/API.md](../docs/API.md).

## Modüller

| Modül | Ne |
|---|---|
| `tambur.py` | Modelsiz görüntü işleri: fotoğraf açma (EXIF), eğik kutuyu düz kesme, kırmızı sınır, JPEG |
| `yolo.py` | Ultralytics YOLO OBB sarmalayıcısı (`TamburBulucu`), en güvenli tamburu seçme |
| `ocr.py` | `RakamOcr` (ONNX: ön işleme + CTC çözme), `VllmOcr` (PaddleOCR-VL, vLLM) |
| `hat.py` | Hattın adımları ve kararı; `Okuyucu` (sunucusuz kullanım) |
| `api.py` | HTTP servisi: anahtar, dosya kontrolü, kabul kapısı, süre sınırı |
| `ayarlar.py` | Ortam değişkenleri (açıklamalı) |
| `cli.py` | `sayac-oku` |

Kod bol açıklamalıdır (Türkçe); her satırın ne yaptığı yanında yazar.

## Testler

```bash
pytest -q
```

YOLO ve OCR sahte nesnelerle değiştirilir; tambur görüntüleri çizilir (depoda fotoğraf yok). Testler
kırmızı sınırın iki yöntemini, ters tamburu, EXIF'i, CTC çözmeyi, servisin bütün hata kodlarını ve
kabul kapısını sınar.
