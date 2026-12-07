# Katkı rehberi

Katkınız için teşekkürler. Hata bildirimi, ölçüm sonucu, belge düzeltmesi ve kod katkısı memnuniyetle
karşılanır.

## Önce okuyun

- **Gerçek sayaç fotoğrafı paylaşmayın** (issue, PR, test verisi). Fotoğraflar seri no, barkod, adres gibi
  kişisel veri içerebilir. Gerekirse yalnızca tamburun kırpıntısını (`sayac-oku --kaydet` çıktısı)
  başka bilgi görünmeyecek biçimde ekleyin. Ayrıntı: [docs/VERI_VE_GIZLILIK.md](docs/VERI_VE_GIZLILIK.md).
- Katkınız depo lisansıyla (**AGPL-3.0**) yayımlanır.

## Geliştirme ortamı

```bash
python -m venv .venv && source .venv/bin/activate
pip install -e "sunucu[test]"
cd sunucu && pytest -q                       # modeller gerekmez
```

Uçtan uca denemek için: `pip install -e "sunucu[yerel]"`, `python modeller/indir.py --sunucu`.
Mobil: `cd mobil/sayac_okuma_hatti && flutter test && flutter analyze`.

## Kod kuralları

- Tanımlayıcılar, açıklamalar ve belgeler **Türkçe**. Kod bol açıklamalıdır: her satırın ne yaptığı ve
  yeni bir kavramın (ör. Lab renk uzayı, CTC çözme) kısa anlatımı yanında yazar. Okuyan kişi Python, Dart
  ya da görüntü işlemede yeni olabilir.
- Basit ve anlaşılır kod tercih edilir; soyutlama ancak gerçekten tekrar varsa.
- **Hat iki dilde aynıdır.** `sunucu/sayac_okuma/tambur.py` ya da `ocr.py`'deki bir değişiklik
  `mobil/sayac_okuma_hatti/lib/src/hat/`'a da yapılmalı ve eşdeğerlik sınanmalı (`araclar/esdeger/`).
- Bütün testler geçmeli; yeni davranışa test eklenmeli (testlerde fotoğraf yerine çizilmiş tambur).

## Doğruluğu etkileyen değişiklikler

Kırmızı sınır, kesme, OCR ön işleme ya da model değişikliği önerirken kendi etiketli setinizde **önce ve
sonra** ölçün ve PR'a özet ekleyin:

```bash
python araclar/degerlendir.py <sınav seti> --yerel --etiket once
python araclar/degerlendir.py <sınav seti> --yerel --etiket sonra --onceki degerlendirme/<once>/ozet.json
```

Kabul ölçütü: tam doğru artmalı ya da aynı kalmalı, **yanlış sayısı artmamalı** (yanlış endeks, boş
endeksten kötüdür). Kaç fotoğrafta ölçtüğünüzü ve setin nasıl oluştuğunu yazın; fotoğrafları eklemeyin.

## Commit ve PR

- Küçük, tek konulu PR'lar. Açıklamada ne değişti, neden ve nasıl sınandı.
- Model dosyalarını (`*.pt`, `*.onnx`, `*.tflite`) git'e eklemeyin; yeni model önerisi için ölçüm ve eğitim
  ayrıntılarını paylaşın, yayın Releases üzerinden yapılır.
