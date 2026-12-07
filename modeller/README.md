# Modeller

Eğitilmiş modeller git deposunda değil, **[GitHub Releases](https://github.com/ksglmehmet/Dogalgaz_Sayac_Okuma_Projesi/releases)**
sayfasındadır. İndirmek ve sağlama toplamını doğrulamak için (depo kökünde):

```bash
python modeller/indir.py            # hepsi (~120 MB)
python modeller/indir.py --sunucu   # sunucu / komut satırı: tambur_obb.pt + rakam_ocr.onnx (~41 MB)
python modeller/indir.py --mobil    # mobil: iki .tflite + rakam_ocr.onnx (~99 MB)
```

| Dosya | Ne | Kim kullanır | Boyut |
|---|---|---|---|
| `tambur_obb.pt` | Tambur bulucu, YOLO11s-OBB (PyTorch) | sunucu, `sayac-oku` | 19,9 MB |
| `tambur_yolo.tflite` | Aynı model, LiteRT fp32, girdi 640×640 | mobil (fotoğraf) | 39,1 MB |
| `tambur_yolo_serit.tflite` | Aynı model, LiteRT fp32, girdi 640 en × 384 boy | mobil (canlı şerit, isteğe bağlı) | 39,1 MB |
| `rakam_ocr.onnx` | Rakam okuyucu, ince ayarlı PP-OCRv6 small (CTC), çıktı yalnızca boş + 10 rakam | sunucu (`OCR_MOTORU=onnx`), `sayac-oku`, mobil | 21,2 MB |

SHA-256 özetleri: [`SHA256SUMS`](SHA256SUMS).

## Lisans

Modeller bu deponun lisansıyla, **AGPL-3.0** ile yayımlanır. Tambur modeli Ultralytics YOLO11 ile
eğitildi; Ultralytics AGPL-3.0'dır ve eğitilen ağırlıkları da bu kapsamda sayar. Rakam modeli
PaddleOCR'ın (Apache-2.0) PP-OCRv6 small ağırlığından ince ayarlandı. Ayrıntı: [docs/LISANS_NOTLARI.md](../docs/LISANS_NOTLARI.md).

## Model kartı: tambur bulucu (`tambur_obb.pt`)

| | |
|---|---|
| Görev | Sayaç fotoğrafında endeks tamburunu **döndürülmüş kutu** (OBB) ile bulmak |
| Mimari | YOLO11s-OBB (Ultralytics 8.4), ~9,7 M parametre |
| Başlangıç ağırlığı | `yolo11s-obb.pt` (DOTA veri setinde ön eğitimli, genel) |
| Sınıflar | `0 tambur`, `1 barkod`. **Yalnızca sınıf 0 kullanılır**; barkod sınıfı eski bir hedeften kaldı, kod yok sayar |
| Eğitim verisi | Türkiye'de sahada çekilmiş 851 doğalgaz sayacı fotoğrafı (791 eğitim, 60 doğrulama); farklı marka ve tipler (G4, G6, G16 …), eğik, gölgeli, yansımalı çekimler. Fotoğraflar kişisel veri içerebildiği için **yayımlanmaz** |
| Etiket tanımı | Endeks penceresindeki dönen hanelerin tamamı (siyah tam haneler + kırmızı ondalık haneler), banttan taşmadan; `m³` yazısı ve çerçeve dahil değil ([egitim/yolo/README.md](../egitim/yolo/README.md) § 2) |
| Eğitim | 150 tur, girdi 1024 px, batch 16, AdamW (otomatik), `degrees=20`, yatay/dikey çevirme kapalı (aynalanmış tamburda kırmızı sola geçer); NVIDIA L4'te 42 dakika |
| Doğrulama (60 fotoğraf) | tambur: kesinlik 1,00 · duyarlılık 1,00 · mAP50 0,995 · mAP50-95 0,951 |
| Hız | İşlemcide (1024 px) ~0,1–0,3 sn; telefonda (640 px, GPU) ~175 ms |

**Bilinen sınırlar:** yatık (90°) ya da çok çapraz (30–60°) çekilmiş fotoğraflarda tambur kaçabilir;
doğrulama seti küçük (60) olduğu için mAP iyimserdir. Gerçek başarının ölçüsü uçtan uca endeks
doğruluğudur: [docs/OLCUMLER.md](../docs/OLCUMLER.md).

**Dışa aktarma:** `.tflite` dosyaları aynı ağırlıkların yeniden eğitimsiz farklı girdi boyuyla dışa
aktarımıdır (`export(format="litert", imgsz=640)` ve `imgsz=[384, 640]`); komutlar
[egitim/yolo/README.md](../egitim/yolo/README.md) § 7.

## Model kartı: rakam okuyucu (`rakam_ocr.onnx`)

| | |
|---|---|
| Görev | Kırmızının solundaki kırpıntıdaki rakamları okumak (endeks) |
| Mimari | PaddleOCR PP-OCRv6 small metin tanıma (CTC), ~20 MB |
| Başlangıç ağırlığı | PaddleOCR'ın resmi `PP-OCRv6_small_rec` ağırlığı |
| Eğitim verisi | Hattın ürettiği tambur kırpıntıları (kırmızının solu, JPEG 95) ve insanın okuduğu endeks. Sınav setindeki fotoğraflar ve **aynı endeksi taşıyan kopyaları** eğitimden çıkarıldı (sızıntı olmasın) |
| Eğitim | 50 tur, öğrenme hızı 0,0002 (ısınma 2 tur), batch 32; NVIDIA L4'te ~6 dakika |
| Son ek | Modelin sonuna bir `Gather` düğümü eklendi: çıktı ~18 700 karakter yerine yalnızca boş + 10 rakam. Olasılıklar softmax'tan sonra seçildiği için okuma değişmez ([egitim/ocr/rakam_onnx.py](../egitim/ocr/rakam_onnx.py)) |
| Girdi | `[1, 3, 48, W]` float32, RGB, `piksel / 127,5 − 1`; boy 48, oran korunur |
| Çıktı | `[1, T, 11]` olasılık; sınıf 0 = boş, 1…10 = `0`…`9` |

Saha sınav seti (136 fotoğraf, eğitimde yok), aynı kırpıntılar, tam doğru endeks:

| OCR | Tam doğru |
|---|---|
| PP-OCRv6 small, hazır ağırlık (yalnızca rakam çözme) | %81,6 |
| PaddleOCR-VL-1.6 (0,9 B, GPU) | %82,4 |
| **PP-OCRv6 small, ince ayarlı (bu model)** | **%89,0** |

## Kendi modelinizi eğitmek

- Tambur bulucu: [egitim/yolo/README.md](../egitim/yolo/README.md)
- Rakam okuyucu: [egitim/ocr/README.md](../egitim/ocr/README.md)

Yeni modeller **aynı dosya adları ve aynı biçimle** dışa aktarılırsa sunucu ve mobil kod değişmeden
çalışır (YOLO'nun girdi boyu ve sınıf sayısı modelden okunur). Yayımlamadan önce `.pt` dosyasını
temizleyin: Ultralytics eğitim makinesinin kullanıcı adını, klasör yollarını ve git bilgisini dosyanın
içine yazar ([egitim/yolo/agirlik_temizle.py](../egitim/yolo/agirlik_temizle.py)).
