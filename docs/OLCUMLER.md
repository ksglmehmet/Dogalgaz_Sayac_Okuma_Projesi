# Ölçümler

Bütün ölçümler sahada çekilmiş, insan tarafından okunmuş (etiketlenmiş) doğalgaz sayacı fotoğraflarıyla
yapıldı. Fotoğraflar kişisel veri içerebildiği için yayımlanmaz ([VERI_VE_GIZLILIK.md](VERI_VE_GIZLILIK.md));
kendi verinizle aynı ölçümleri `araclar/degerlendir.py` ile yapabilirsiniz.

**"Tam doğru"** = dönen endeksin bütün haneleri etiketle aynı. Kısmen doğru okuma doğru sayılmaz.

## Veri setleri

| Set | Fotoğraf | Açıklama |
|---|---|---|
| Saha sınav seti | 150 (146'sında endeks okunabiliyor) | Saha okuyucularının çektiği fotoğraflar, farklı marka ve tipler. **Hiçbir eğitime girmedi**: YOLO eğitiminden dosya özetiyle (md5), OCR eğitiminden aynı endeksi taşıyan kopyalarıyla birlikte çıkarıldı |
| Etiketli set | 834 | Sınav setini de içeren daha geniş set; bileşen karşılaştırmaları (kırmızı sınır, YOLO girdi boyu, Python ↔ Dart) bunda yapıldı. Bir kısmı OCR eğitiminde kullanıldığı için mutlak oranlar iyimserdir; **farklar** anlamlıdır |
| YOLO eğitim/doğrulama | 851 (791 / 60) | Tambur kutusu etiketli; sınav setiyle ortak fotoğraf yok |

## Uçtan uca: sunucu hattı (v1.0.0)

`python araclar/degerlendir.py <saha sınav seti> --yerel --ocr-guven 0` — YOLO `tambur_obb.pt` (1024, işlemci),
karma kırmızı sınır, ONNX rakam OCR'ı, güven eşiği kapalı (eşikli sonuç aşağıda):

| | Sonuç |
|---|---|
| Endeksi okunabilir fotoğraf | 146 |
| **Tam doğru** | **137 (%93,8)** |
| Yanlış | 9 |
| Boş (uyarıyla null) | 0 |
| Okunamaz 4 fotoğraf (etiket "okunamıyor") | 4'ünde de sayı döndü |
| Süre, ortanca (geliştirme bilgisayarı, işlemci) | 0,22 sn |

Yanlışların dökümü:

| Neden | Sayı |
|---|---|
| OCR bir haneyi yanlış okudu (ör. `1↔0`, `9↔6`, `8↔9`; yarım dönmüş çark, yansıma) | 6 |
| Kırmızı sınır yanlış yerde bulundu, ondalıklar endekse karıştı (5 hane yerine 8) | 1 |
| Etiket eksik: G16 sayaç eski "ilk 5 hane" kuralıyla etiketlenmiş, hat 6 haneyi doğru okumuş olabilir | 2 |

### OCR güven eşiği

Aynı koşuda OCR güveni (0–1) ile doğru/yanlış ilişkisi: doğru okumaların en düşük güveni 0,878, ortancası
1,00. Yanlışların bir kısmı düşük güvenli:

| `OCR_EN_AZ_GUVEN` | Engellenen yanlış (13'ten: 9 yanlış + 4 okunamaz) | Kaybedilen doğru (137'den) |
|---|---|---|
| 0,80 | 2 | 0 |
| 0,85 | 3 | 0 |
| 0,90 | 3 | 1 |
| 0,95 | 5 | 1 |

Varsayılan eşik **0,85**. Bu sette etkisi (150 fotoğraf, okunamaz 4 dahil):

| | Eşik yok | Eşik 0,85 |
|---|---|---|
| Tam doğru | 137 | 137 |
| Doğru reddedilen (okunamaz fotoğrafta null) | 0 | 2 |
| Yanlış endeks | 13 | 10 |
| Dönen endekslerin doğru olanı | %91,3 | %93,2 |

Eşik aynı sette seçildiği için iyimserdir; kendi sınav setinizde `--ocr-guven` ile ölçün.

## OCR seçimi (aynı kırpıntılar)

Kırpıntılar sunucu hattından (kırmızının solu, JPEG 95); saha sınav setinin 136 fotoğrafı, tam doğru:

| OCR | Boyut | Donanım | Tam doğru |
|---|---|---|---|
| PaddleOCR-VL-1.6, `OCR:` görevi | ~1,9 GB | GPU (vLLM) | %82,4 |
| PP-OCRv6 small, hazır, PaddleOCR'ın çözmesi | 20 MB | işlemci | %75,0 |
| PP-OCRv6 small, hazır, yalnızca rakam çözme | 20 MB | işlemci | %81,6 |
| PP-OCRv6 medium, hazır | 73 MB | işlemci | %85,3 |
| **PP-OCRv6 small, ince ayarlı, yalnızca rakam** | **20 MB** | **işlemci** | **%89,0** |

OCR süresi: işlemcide kırpıntı başına ~7 ms (geliştirme bilgisayarı), telefonda ~110 ms.

## Kırmızı sınır: mutlak (HSV) ve karma (göreli Lab a\*, sonra HSV)

Etiketli set (834), YOLO 640, ince ayarlı OCR. Renk bozulması YOLO'dan sonra kesilen tambura uygulandı
(YOLO etkilenmez). Tam doğru, 834'te (parantezde saha sınav setinin 136'sında):

| Renk | Mutlak | Karma | Yalnız mutlak doğru / yalnız karma doğru |
|---|---|---|---|
| Fotoğrafın kendisi | 788 (122) | **809 (128)** | 3 / 24 |
| Mavi ton + %40 soluk (ekrandan çekim gibi) | 679 (98) | **743 (108)** | 1 / 65 |
| Yeşil ton | 700 (103) | **780 (119)** | 1 / 81 |
| %60 soluk | 775 (116) | **782 (118)** | 3 / 10 |
| Sarı ton (akkor lamba) | 804 (125) | **809 (128)** | 6 / 11 |

Yalnız göreli yöntem (yedeksiz) soluk ve mavi tonda kırmızıyı sık bulamıyor (598 ve 644); bu yüzden mutlak
yöntem yedek kalır. Eşikler ölçümden önce seçildi.

## YOLO girdi boyu (mobil)

Etiketli set (834), aynı ağırlıklar (yeniden eğitimsiz):

| Girdi | Tambur bulunan | Tam doğru, hepsi | Tam doğru, saha (136) | YOLO süresi (geliştirme PC'si, işlemci, ortanca) |
|---|---|---|---|---|
| 640×640 (gri dolgulu şerit) | 833 | 788 (%94,5) | 122 (%89,7) | 283 ms |
| 640×384 (dolgusuz şerit) | 833 | 784 (%94,0) | 121 (%89,0) | 152 ms |

(Bu tablo mutlak kırmızı sınırla ölçüldü.) Kutularda açı ve boy aynı; fark tamburun uzunluğunda (ortanca
2 px). Model 1024 kare girdiyle eğitildi; tam fotoğrafta 640 ile saha setinde 1024 kadar doğru.

## YOLO doğrulama metrikleri

`tambur_obb.pt`, 60 doğrulama fotoğrafı: tambur kesinlik 1,00 · duyarlılık 1,00 · mAP50 0,995 ·
mAP50-95 0,951. NVIDIA L4'te çıkarım 5,1 ms/görsel; işlemcide ~0,1–0,3 sn.

## Python ↔ Dart eşdeğerliği

Etiketli set (834), aynı YOLO kutuları, `araclar/esdeger/`:

| | Sonuç |
|---|---|
| Kesilen tambur boyutu aynı | 833/833 |
| Kırmızı sınır yöntemi aynı | 833/833 |
| Kırmızı sınır sütunu aynı / ≤2 px | 768/833 / 833/833 |
| Tam doğru endeks | Python 795, Dart 791 (saha 128 / 125) |

Kalan küçük fark JPEG çözücüsünden ve Lab çevirmesinin kayan noktalı hesabından (OpenCV'den ±1) gelir.

## Telefon (Redmi Note 10S, 8 GB RAM, MIUI 14)

| İş | Süre |
|---|---|
| Galeriden fotoğraf okuma (1200×1600), toplam | 454 ms |
| ↳ YOLO (640, GPU) | 175 ms |
| ↳ OCR | 110 ms |
| Canlı modda bir okuma | ~490 ms |
| Karşılaştırma: YOLO 1024, işlemci | 2401 ms (toplam 2777 ms) |
| Modellerin yüklenmesi (GPU hazırlığı dahil) | birkaç saniye, uygulama başına bir kez |

Canlı modda (son 5 okumanın 3'ü aynıysa kesinleşir) kesinleşen endekslerin %90'ın üstü doğru gözlendi
(sayım yapılmadı). Hedef el terminalinde (Zebra TC27) ve pil tüketimi henüz ölçülmedi.

## Kapasite (sunucu, ilk hat)

NVIDIA L4 + PaddleOCR-VL, iki okumalı eski hat: kabul kontrolü 8 ile sürekli **~5–7 istek/sn**, 504 yok
([TASARIM_KARARLARI.md](TASARIM_KARARLARI.md) § 3.1). Tek okumalı hat ve ONNX motoru için henüz ölçülmedi.
