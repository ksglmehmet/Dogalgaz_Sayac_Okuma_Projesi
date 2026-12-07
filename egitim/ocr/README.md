# Rakam okuyucu: PP-OCRv6 small ince ayarı

Bu kılavuz, kırmızının solundaki kırpıntıyı okuyan küçük OCR modelini kendi verinizle ince ayarlamayı
anlatır. Yayımlanan model (`modeller/rakam_ocr.onnx`) bu adımlarla üretildi.

## Neden küçük model ve ince ayar?

Hat önce PaddleOCR-VL-1.6 (0,9 milyar parametreli görsel dil modeli, GPU) ile çalıştı. Telefonda çalışacak
bir model arandığında aynı kırpıntılarda PaddleOCR'ın küçük tanıma modelleri ölçüldü
([docs/OLCUMLER.md](../../docs/OLCUMLER.md) § OCR):

| Model | Boyut | Saha sınav seti, tam doğru |
|---|---|---|
| PaddleOCR-VL-1.6 (GPU) | ~1,9 GB | %82,4 |
| PP-OCRv6 small, hazır, "yalnızca rakam" çözme | 20 MB | %81,6 |
| PP-OCRv6 medium, hazır | 73 MB | %85,3 |
| **PP-OCRv6 small, ince ayarlı** | **20 MB** | **%89,0** |

Kırpıntılar tek tip (yalnızca rakam, aynı yazı tipi ailesi, benzer boyut) olduğu için küçük bir modelin
birkaç yüz örnekle ince ayarı, genel amaçlı büyük modeli geçti. Hatalar okuyucular arasında büyük ölçüde
ortaktı: yarım dönmüş çark, yansıma, kirli cam.

## Adımlar

```
etiketli fotoğraflar ──kirpinti_uret.py──► kırpıntılar + liste.csv
                     ──ince_ayar.py veri──► egitim.txt / dogrulama.txt (sınav ve kopyaları hariç)
                     ──ince_ayar.py egit──► model/best_accuracy (PaddleOCR)
                     ──ince_ayar.py cevir─► cikarim/inference.onnx
                     ──rakam_onnx.py──────► modeller/rakam_ocr.onnx (boş + 10 rakam)
                     ──ince_ayar.py olc───► sınav setinde hazır / ince ayarlı karşılaştırma
```

### 1. Kırpıntılar

Kırpıntılar servisin ve telefonun OCR'a verdiğinin **aynısı** olmalı (YOLO → düz kesme → kırmızı sınır →
kırmızının solu → JPEG 95). Bu yüzden hattın kendi koduyla üretilir:

```bash
pip install -e "sunucu[yerel]"
python egitim/ocr/kirpinti_uret.py veri/etiketli_1 veri/etiketli_2 --sinav veri/saha_sinav --cikti veri/ocr_kirpinti
```

Her klasörde `etiketler.csv` (`dosya;endeks`) olmalı. Etiket, **insanın gözle okuduğu** bütün tam
hanelerdir (G16'da 6–7 hane). Okunamayan haneli (X'li) ya da boş etiketler atlanır.

### 2. Sızıntıya dikkat

Aynı sayacın birden çok fotoğrafı (farklı gün, farklı sıkıştırma) setlerde tekrar edebilir. Sınav
setindeki bir fotoğrafın kopyası eğitime girerse model cevabı görmüş olur ve sınav sonucu şişer.
`ince_ayar.py veri` adımı sınav setiyle **aynı endeksi taşıyan** her kırpıntıyı eğitimden çıkarır;
eğitim/doğrulama ayrımı da endekse göre yapılır.

### 3. Eğitim

PaddleOCR deposunu klonlayın ve PaddlePaddle'ı kurun (NVIDIA GPU önerilir; işlemcide 12 tur ~3 saat,
L4'te 50 tur ~6 dakika):

```bash
git clone https://github.com/PaddlePaddle/PaddleOCR ~/PaddleOCR
python -m venv .venv-ocr && source .venv-ocr/bin/activate
pip install paddlepaddle-gpu==3.3.1 -i https://www.paddlepaddle.org.cn/packages/stable/cu126/   # işlemci: paddlepaddle==3.3.1
pip install -r ~/PaddleOCR/requirements.txt
pip install paddle2onnx==2.1.0 onnx onnxruntime==1.32.0 pyyaml opencv-python-headless
pip install -e sunucu                         # olc adımı ön işlemeyi buradan alır

python egitim/ocr/ince_ayar.py --veri veri/ocr_kirpinti --paddleocr ~/PaddleOCR --adim hepsi --gpu --tur 50
python egitim/ocr/rakam_onnx.py veri/ocr_kirpinti/ince_ayar/PP-OCRv6_small_rec/cikarim --hedef modeller/rakam_ocr.onnx
```

Ayarlar: resmi `PP-OCRv6_small_rec` ağırlığından başlanır, öğrenme hızı 0,0002 (2 tur ısınma), batch 32,
her tur sonunda doğrulama; en iyi tur `best_accuracy` olarak saklanır.

### 4. Ölçmek

`ince_ayar.py olc` yalnızca OCR'ı ölçer (kırpıntılar sabit). Asıl ölçü uçtan uca endeks doğruluğudur:

```bash
python araclar/degerlendir.py veri/saha_sinav --yerel --ocr modeller/rakam_ocr.onnx
```

Mobilde aynı modelin sonucu aynıdır (ön işleme ve CTC çözme Python ↔ Dart birebir; `araclar/esdeger/`).

## Notlar

- Model yalnızca rakam okur; tamburda harf olmadığı için bu bir kısıt değil, bir kazançtır (yanlış harf
  okuması imkânsız).
- OCR güveni (okunan rakamların olasılık ortalaması) sunucuda isteğe bağlı bir eşikle kullanılabilir
  (`OCR_EN_AZ_GUVEN`); kendi sınav setinizde ölçerek seçin.
- `inference.yml`'deki karakter sözlüğü modelle birlikte gelir; `rakam_onnx.py` rakamların sınıf
  numaralarını oradan bulur.
