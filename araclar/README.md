# Araçlar

Depo kökünden çalıştırılır. Etiketli fotoğraf klasörü biçimi: fotoğraflar + `etiketler.csv`
(`;` ayraçlı, başlıkta `dosya` ve `endeks` sütunları; `X` okunamayan hane, `YOK`/`NULL`/boş = endeks
görünmüyor). Çıktılar `degerlendirme/` altına yazılır (git dışı; dosya adları içerir).

| Araç | Ne yapar | Gereken |
|---|---|---|
| [`degerlendir.py`](degerlendir.py) | Etiketli fotoğrafları okur (`--yerel` sunucusuz ya da `--url` servise karşı), tam doğru / yanlış / boş sayar, `--onceki` ile iki koşuyu karşılaştırır | `sunucu[yerel]` (yerel kip) |
| [`yuk_testi.py`](yuk_testi.py) | Servise aynı anda çok istek atar: durum kodları (503/504), süreler, tutarlılık | yalnızca Python |
| [`telefon_kayitlari.py`](telefon_kayitlari.py) | Mobil örnek uygulamanın okuma kayıtları zip'ini açar, `etiketler.csv` üretir | yalnızca Python |
| [`esdeger/`](esdeger/) | Python ↔ Dart hattı eşdeğerliği: `hazirla.py` → `dart run tool/esdeger.dart` → `karsilastir.py` | `ai-edge-litert`, Dart |

```bash
python araclar/degerlendir.py veri/saha_sinav --yerel --etiket temel
python araclar/degerlendir.py veri/saha_sinav --yerel --etiket esik085 --ocr-guven 0.85 \
       --onceki degerlendirme/<temel koşusu>/ozet.json
SAYAC_API_KEY=... python araclar/yuk_testi.py --eszamanli 100 --toplam 1000 veri/ornek/*.jpg
```

**Ölçüm ilkeleri** (projede bütün kararlar böyle verildi):

- Sınav seti hiçbir eğitime girmez; aynı sayacın kopyaları da (aynı endeks / aynı dosya özeti).
- Bir değişiklik, kazandırdığı doğrularla birlikte **ürettiği yeni yanlışlarla** değerlendirilir; yeni
  yanlış üreten değişiklik alınmaz.
- Eşik ve ayarlar mümkünse ölçümden önce seçilir; ölçülen sette seçilen eşik iyimserdir.
