# Tasarım kararları

Bu belge hattın neden böyle olduğunu anlatır: hangi seçenekler vardı, hangisi ölçülerek seçildi, neler
denenip bırakıldı. Kararların çoğu etiketli saha fotoğraflarıyla yapılan ölçümlere dayanır
([OLCUMLER.md](OLCUMLER.md)).

## 1. İş kuralları

### 1.1 Belirsizse reddet

Yanlış bir endeks yanlış faturaya dönüşür; dönmeyen bir endeks ise okuyucunun elle girmesiyle kapanır. Bu
yüzden hat **emin olamadığında sayı uydurmaz**: `endeks: null` ve nedenini söyleyen bir `uyari` döner.

| Uyarı | Ne zaman |
|---|---|
| `tambur_bulunamadi` | YOLO güveni 0,50 ve üstü bir tambur bulamadı |
| `ondalik_alan_bulunamadi` | Tamburda kırmızı (ondalık) alan bulunamadı; OCR hiç yapılmaz |
| `endeks_okunamadi` | OCR hiç rakam okumadı |
| `dusuk_ocr_guveni` | OCR güveni eşiğin altında (varsayılan 0,85; § 3.4) |

Hedef "%100 okuma" değildir; hedef **dönen sayının güvenilir olmasıdır**. Ölçümlerde bu yüzden doğruluğun
yanında "güvenilirlik" (dönen endekslerin doğru olanı) ve "yanlış" sayısı ayrıca izlenir.

### 1.2 Endeks = kırmızının solundaki bütün haneler

Sayacın tamburunda siyah zeminli haneler tam m³'tür, kırmızı zeminli ya da kırmızı çerçeveli haneler
ondalıktır. Endeks, kırmızı alanın **solundaki bütün hanelerdir**; baştaki sıfırlar dahil:

| Sayaç | Örnek | Endeks |
|---|---|---|
| G4 (konut) | `01234` + kırmızı `567` | `01234` (5 hane) |
| G16 ve üstü | `015595` + kırmızı `12` | `015595` (6–7 hane) |

İlk sürümler "ilk 5 hane"yi alıyordu; büyük sayaçta yanlış olduğu için bırakıldı. Ondalık haneler
alınmaz: dönerken iki rakam arasında kalabilirler ve faturaya girmezler.

### 1.3 Kırmızı bulunamazsa OCR yapılmaz

Kırmızısız bir tamburda nerenin endeks olduğu bilinemez. Bütün tamburu okuyup rakamları döndürmek
ondalıkları endekse karıştırır (`01234567`). Seçenek değerlendirildi ve reddedildi; null + uyarı döner.

### 1.4 Tek okuma

Kural tabanlı ilk hatta (§ 4) model bütün fotoğrafı okuyordu; seri no ya da telefon numarasının endeks
sanılmasını yakalamak için her okuma ikinci bir okumayla doğrulanıyor, uyuşmazlıkta üçüncü bir "hakem"
okuması yapılıyordu. YOLO hattında OCR'a yalnızca tamburun kırmızıdan önceki parçası gider; başka yazı
yoktur. İkinci okuma gereksizleşti ve kaldırıldı: istek başına bir OCR.

## 2. Hattın parçaları

### 2.1 Tambur YOLO ile bulunur (kurallar yerine)

Önceki hat tam fotoğrafı bir görsel dil modeline okutup gelen metinden endeksi **kurallarla** seçiyordu
(5–7 haneli sayı, birime yakınlık, barkoda uzaklık …). Kurallar her yeni sayaç tipinde bozuldu:
seri numarası, telefon numarası, "EN 1359" gibi standart numaraları endeks sandı; kural sayısı arttıkça
biri düzelirken diğeri bozuldu. Tamburu bir nesne tespit modeliyle bulup **yalnızca tamburu** okumak bu
sınıf hataları kökten kaldırdı.

**OBB (döndürülmüş kutu)** seçildi: eğik çekilmiş sayaçta dik kutu komşu yazıları kırpıntıya sokar;
OBB kutusu düzleştirilip **paysız** kesilir. Model `yolo11s-obb`; `11n` ancak büyük setle eğitilip aynı
test setinde tambur kaçırma ve kesme kalitesinde `11s`'ten geri kalmadığı ölçülürse.

### 2.2 Kırmızı sınır renkten bulunur

Kırmızının başladığı sütun OCR ya da ikinci bir modelle değil, piksel renginden bulunur (~1 ms).
Her sütunun "kırmızılığı" ölçülür; soldan sağa en büyük artışın olduğu yer sınırdır. İki yöntem art arda:

1. **Göreli (Lab a\*):** sütunun kırmızılığı tamburun en az kırmızı sütunlarına göre ölçülür. Mavi/yeşil
   ton, beyaz dengesi ya da soluk boya bütün tamburu birlikte kaydırdığı için sabit eşikten dayanıklıdır.
2. **Mutlak (HSV):** önce canlı, bulunamazsa soluk kırmızı eşiği. Göreli yöntem bulamazsa kullanılır.

Kırmızı solda çıkarsa tambur 180° ters kesilmiştir; çevrilir. Kesim sınırın 2 piksel solundan yapılır
(kırmızı çerçeve OCR'a girmesin). Eşikler ölçümden önce seçildi, ölçüme göre ayarlanmadı.

Ölçüm (834 fotoğraf, tam doğru endeks): yalnız mutlak 788 → karma 809; yapay mavi tonda 679 → 743, yeşil
tonda 700 → 780. **Sınır:** kırmızının hiç görünmediği fotoğrafta (flaş yansıması) renk güvenilir değil.
Kalıcı çözüm olarak ondalık alanın YOLO'ya ayrı sınıf olarak öğretilmesi planlanıyor.

### 2.3 OCR: ince ayarlı küçük model (varsayılan)

| Seçenek | Saha sınav seti | Donanım |
|---|---|---|
| PaddleOCR-VL-1.6 (görsel dil modeli, vLLM) | %82,4 | sunucu GPU'su |
| PP-OCRv6 small, ince ayarlı (`rakam_ocr.onnx`) | **%89,0** | işlemci / telefon |

Aynı kırpıntılarda küçük modelin ince ayarlı hali büyük genel modeli geçti; işlemcide ve telefonda
çalışıyor, GPU ve ağ gerektirmiyor. Sunucuda varsayılan `OCR_MOTORU=onnx`; VL isteğe bağlı (`vllm`).

Çıktı yalnızca **boş + 10 rakam**: modelin sonuna bir seçim düğümü eklendi. Tamburda harf olmadığı için
"O/0", "l/1" gibi karışmalar imkânsızlaşır; telefonda çıktı tablosu ~1.700 kat küçülür.

### 2.4 JPEG 95 gidiş-dönüş

OCR modeli, hattın ürettiği **JPEG 95** kırpıntılarla eğitildi. Sunucuda da telefonda da kırpıntı
OCR'dan önce JPEG 95'ten geçirilir: model eğitimde gördüğü sıkıştırma izini görür. Telefonda bu iş
Android'in kendi kodlayıcısına (libjpeg-turbo, OpenCV ile aynı aile) bırakıldı; saf Dart kodlayıcısı
834 fotoğrafta 5 okumayı bozdu.

### 2.5 Görsel boyutları

- YOLO eğitimi ve sunucuda çıkarım **1024 px**: tambur fotoğrafta ince bir şerittir.
- Telefonda **640 px** (aynı ağırlık, yeniden eğitimsiz): saha setinde 1024 kadar doğru, YOLO süresi
  2,4 sn (işlemci, 1024) → 175 ms (GPU, 640). Canlı şerit için 640×384 dikdörtgen girdi (dolgu yok,
  hesap ~%40 az; doğruluk farkı ölçüm oynaması içinde).

## 3. Servis

### 3.1 Kabul kontrolü (aynı anda en çok 8 istek)

Bir GPU modeli (vLLM) gelen her isteği hemen işlemeye başlar ve kaynağı hepsine paylaştırır. 200 istek
birden gelince her biri 15–20 sn sürdü; süre sınırıyla **hiçbiri** yetişemedi (1200/1200 istek 504).
Servis bu yüzden hatta aynı anda en çok `ESZAMANLI_MODEL_ISTEGI` (8) isteği alır; fazlası en çok 1 sn
bekler, yer açılmazsa hemen **503 + `Retry-After: 1`** alır ve istemci tekrar dener. NVIDIA L4'te
ölçüm (200 eşzamanlı, 2000 istek):

| Kapı | Hız | 504 |
|---|---|---|
| 8 | 5,9 istek/sn | 0 |
| 16 | 5,8–6,8 istek/sn | 17–20 |
| 24 | 5,3 istek/sn | 51 |
| 32 | 4,1 istek/sn | 85 |

Kabul kontrolü, süre sınırının tek başına yapamadığını yaptı: GPU yetişemeyecek işe harcanmıyor. Bu ölçüm
VL motoruyla ve eski (iki okumalı) hatla yapıldı; ONNX motorunda ve tek okumada yeniden ölçülmeli
(`araclar/yuk_testi.py`).

### 3.2 Süre sınırı 6 sn

Bitmeyen istek **504** alır ve istemci tekrar dener; saha okuyucusu uzun beklemez. İlk sınır 4 sn idi;
net okunan sayaçlar ikinci okumayla sınıra takıldığı için 6 sn'ye çıkarıldı. 10 sn denendi ve geri
çekildi. Tek okumalı hatta istek tipik olarak 0,2–0,4 sn sürer.

### 3.3 Güvenlik

- Her istek `Authorization: Bearer <SAYAC_API_KEY>` ister; anahtar sabit sürede karşılaştırılır. Anahtar
  boşsa servis **açılmaz**.
- vLLM'in kendi anahtarı yalnızca servis ile vLLM arasındadır; vLLM ağa açılmaz.
- CORS varsayılan kapalıdır; tarayıcıdan erişim gerekirse kaynaklar tek tek verilir.
- Konteyner yetkisiz bir kullanıcıyla çalışır; modeller salt okunur bağlanır.

### 3.4 OCR güven eşiği (0,85)

ONNX motoru her okumaya bir güven verir (okunan rakamların olasılık ortalaması). Saha setinde yanlış
okumaların bir kısmı düşük güvenliydi; eşik 0,85 3 yanlışı engelledi, hiçbir doğruyu kaybettirmedi.
"Belirsizse reddet" ilkesine uyduğu için **varsayılan açıktır** (sunucu ve mobil). Eşik aynı sette
seçildiği için iyimserdir; kendi verinizde ölçün. Kapatmak için `OCR_EN_AZ_GUVEN=0`
(mobilde `yukle(ocrEnAzGuven: 0)`). VL motoru güven vermediği için orada uygulanmaz.

## 4. Denenip bırakılanlar

| Deneme | Sonuç |
|---|---|
| Kural tabanlı hat (görsel dil modeli tam fotoğrafı okur, endeks kurallarla seçilir) | Kural sayısı arttıkça biri düzelirken diğeri bozuldu; YOLO hattıyla yer değiştirdi (§ 2.1) |
| İkinci okuma ve hakem okuması | YOLO hattında gereksiz (§ 1.4) |
| Fotoğraf kalitesi kapısı (perspektif ve ışık düzeltmesi) | Kural hattında yedek olarak kullanıldı; YOLO + OBB ile gerek kalmadı |
| Bulanıklık ve gürültü giderme (Richardson-Lucy vb.) | **Rakam uydurdu:** bir fotoğrafta düzeltilmiş görüntüyü iki okuma da aynı *yanlış* sayı olarak okudu; orijinal doğru okunuyordu. Serviste kullanılmaz |
| Kırpıntıyı büyütmek (OCR'dan önce) | Tutarlı kazanç yok |
| Kırpıntıya pay eklemek | Bazı sayaçlarda barkod/seri no tamburun hemen üstünde; pay onları kırpıntıya sokuyor |
| OCR'da 320 px'e dolgu (PaddleOCR eğitim biçimi) ve başka ön işlemeler | Tutarlı kazanç yok; telefondaki dolgusuz ön işleme kaldı |
| 8 bit nicemlenmiş YOLO (w8a32, ~10 MB) | Bilgisayarda çalıştı, telefonda LiteRT ilk çalıştırmada hata verdi; fp32 kullanılıyor |
| Süre sınırını 10 sn yapmak | Geri çekildi; 6 sn |
| Barkod okuma (zxing / OCR) | Kapsam dışı bırakıldı: hedef yalnızca endeks. Barkodu saha uygulaması kendi okuyucusuyla okur |

## 5. Neden el terminalinde?

Sunucuda okuma her fotoğrafı ağdan taşır ve aynı anda yüzlerce okuyucu için GPU kapasitesi ister (§ 3.1).
Okuma **sahadaki cihazda** yapılınca ağ ve eşzamanlılık sorunu ortadan kalkar: okuyucu barkodu okuttuğu
anda aynı kareden endeks okunup ekrana yazılabilir. Bunun için hat Flutter paketine taşındı (YOLO LiteRT
GPU'da, OCR ONNX Runtime ile işlemcide) ve Python hattıyla satır satır eşdeğer tutuldu. Sunucu servisi,
cihazda çalıştıramayan istemciler ve toplu ölçümler için durur.
