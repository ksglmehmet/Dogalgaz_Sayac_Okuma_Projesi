# Ölçümler

## Doğruluk

Etiketli sayaç fotoğraflarında, bu paketteki modellerle ve sunucu hattının kesme koduyla (Python;
Dart hattı bununla eşdeğer, bkz. [HAT.md](HAT.md) § 2). "Tam doğru" = bütün haneler doğru.

| Durum | Tambur bulunan (834 etiketli fotoğraf) | Tam doğru, saha seti (136) |
|---|---|---|
| Tam fotoğraf, YOLO 640 | 834/834 | **122 (%89,7)** |
| Canlı mod benzetimi: tamburun çevresinde fotoğraf boyunun %35'i kadar şerit, YOLO 640 | 833/834 | 123 (%90,4) |
| Karşılaştırma: sunucudaki PaddleOCR-VL, aynı kırpıntılar | | %82,4 |

Bu tablo ilk (mutlak, HSV) kırmızı sınır yöntemiyle ölçüldü. Bugünkü karma yöntemle tam fotoğrafta saha
seti **128/136 (%94,1)**; aşağıdaki "Kırmızı sınır" tablosu.

**Şerit: kare (640×640) ve dikdörtgen (640×384) YOLO girdisi** (2026-11-24).
Şerit telefondaki oranda (en × en·0,604), tamburun merkezinde. Aynı model, yeniden eğitim yok.

| Girdi | Tambur bulunan (834) | Tam doğru, hepsi (834) | Tam doğru, saha (136) | YOLO, geliştirme PC'si işlemcisi (ortanca) |
|---|---|---|---|---|
| 640×640 (gri dolgulu) | 833 | 788 (%94,5) | 122 (%89,7) | 283 ms |
| 640×384 (dolgusuz) | 833 | 784 (%94,0) | 121 (%89,0) | 152 ms |

- Yalnız kare girdinin doğru okuduğu 7, yalnız dikdörtgenin doğru okuduğu 3 fotoğraf; fark küçük.
- Kutular: açı ve boy aynı (fark ortanca 0,1° / 0,3 px); fark tamburun uzunluğunda (fotoğraf pikselinde ortanca
  2 px, %95'te 25 px; dikdörtgen kutu ortalama 2,7 px daha uzun, hiçbirinde baştaki rakamı kesecek kadar kısa
  değil). Neden: model 1024 kare girdiyle eğitildi; kenardaki bağlam (gri dolgu) değişince uç noktaları biraz
  oynuyor. Yeniden eğitimde kare eğitilip dikdörtgen dışa aktarılınca yeniden ölçülmeli.
- Telefonda (GPU) süre henüz ölçülmedi.

**Kırmızı sınır: mutlak (HSV) ve karma (önce göreli Lab a*, bulamazsa HSV)** (2026-11-24).
Tam fotoğraf, YOLO 640; renk bozulması kesilen tambura uygulanır
(YOLO etkilenmez). Tam doğru, 834 fotoğrafta (saha 136'da):

| Renk | Mutlak (v2.7.0) | Karma | Yalnız mutlak doğru / yalnız karma doğru |
|---|---|---|---|
| Fotoğrafın kendisi | 788 (122) | **809 (128)** | 3 / 24 |
| Mavi ton + %40 soluk (ekrandan çekim gibi) | 679 (98) | **743 (108)** | 1 / 65 |
| Yeşil ton | 700 (103) | **780 (119)** | 1 / 81 |
| %60 soluk | 775 (116) | **782 (118)** | 3 / 10 |
| Sarı ton (akkor lamba) | 804 (125) | **809 (128)** | 6 / 11 |

- Yalnız göreli yöntem (yedeksiz) soluk ve mavi tonda kırmızıyı sık bulamıyor (a* farkı eşiğin altında):
  598 ve 644; bu yüzden mutlak yöntem yedek olarak kalır.
- Eşikler (a* farkı ≥ 6, geçiş ≥ 0,35) ölçümden önce seçildi, sonuçlara göre ayarlanmadı.
- Kırmızının hiç görünmediği fotoğrafta (flaş yansıması) iki yöntem de güvenilir değil; kalıcı çözüm
  yeniden eğitimde ondalık alanın YOLO'ya ayrı sınıf olarak öğretilmesi.

- **Saha seti:** sahada çekilmiş 136 fotoğraf; OCR ince ayarında kullanılmadı (aynı endeksi taşıyan
  kopyaları da eğitimden çıkarıldı). Gerçek başarıyı en iyi bu gösterir.
- Telefonda canlı modda (gözlem, 2026-11-23): kesinleşen endekslerin %90'ın üstü doğru; sayım
  yapılmadı.

## Süre (Redmi Note 10S, 8 GB RAM, MIUI 14.0.6, 2026-11-23)

| İş | Süre |
|---|---|
| Modellerin yüklenmesi (YOLO GPU + OCR) | birkaç saniye, uygulama başına bir kez (aşağıya bakın) |
| Galeriden fotoğraf okuma (1200×1600), toplam | 454 ms |
| ↳ YOLO (640, GPU) | 175 ms |
| ↳ OCR | 110 ms |
| Canlı mod, bir okuma | ~490 ms |
| Önceki sürüm: YOLO 1024, işlemci | 2401 ms (toplam 2777 ms) |

Hedef cihaz Zebra TC27 (6 GB RAM, Android 13) ile henüz ölçülmedi.

Yükleme: iki YOLO birlikteyken toplam 9971 ms ölçüldü (YOLO 1024 GPU 5429 ms, YOLO 640 GPU 3927 ms); 1024
kaldırıldıktan sonraki toplam telefonda henüz ölçülmedi.

## Pil

Henüz ölçülmedi. Ölçüm yöntemi: örnek uygulamada ana ekrandaki "Pil ölçümü" kartı (şarj kablosu çıkarılmış,
ekran parlaklığı sabit): boşta, canlı modda ve fotoğraf okumada ortalama akım (mA) ve okuma başına yük (mAh).
Canlı mod 30 ve 15 kare/sn'de ayrı ölçülecek; ikisinde de kesinleşme süresi (canlı ekrandaki ölçüm satırı)
not edilecek.

