# Doğalgaz Sayaç Okuma

🇬🇧 [English](README.md) · 🇹🇷 **Türkçe**

[![Lisans: AGPL-3.0](https://img.shields.io/badge/lisans-AGPL--3.0-blue.svg)](LICENSE)
![Python](https://img.shields.io/badge/python-3.11%2B-3776ab)
![Flutter](https://img.shields.io/badge/flutter-3.38%2B-02569b)

Mekanik doğalgaz sayacının fotoğrafından **endeksi** otomatik okuyan hat. Sahadaki el terminalinde
internetsiz ya da sunucuda HTTP servisi olarak çalışır.

![Örnek okuma: YOLO tamburu buldu, kırmızı sınır renkten bulundu, endeks 048765](docs/gorseller/ornek_1.jpg)

*Gerçek saha fotoğrafları. Barkodlar gizlendi, fotoğraflar sayacın ön yüzüne kırpıldı. Diğer örnekler [aşağıda](#örnekler).*

## Neden?

Saha okuyucusu sayacın barkodunu okutur, endeksi gözüyle okuyup elle girer. Bu yavaş ve hataya açıktır.
Amacımız endeksi aynı fotoğraftan otomatik okumak. Temel ilkemiz şu: **emin değilsek sayı uydurmayız.**
Yanlış endeks yanlış fatura demektir. Okunamayan endeks ise yalnızca elle girilir. Bu yüzden hat, emin
olmadığında `null` döner ve nedenini söyler.

## Nasıl çalışır?

```mermaid
flowchart LR
  A[Fotoğraf] --> B[YOLO OBB<br/>tamburu bul] --> C[Düz kes] --> D[Kırmızı sınır<br/>renkten] --> E[OCR<br/>yalnızca rakam] --> F[Endeks]
```

1. **Tamburu bul:** YOLO11s-OBB, rakam çarklarını eğik kutuyla bulur. Kutu düzleştirilip paysız kesilir.
2. **Ondalığı ayır:** Kırmızı (ondalık) alanın başladığı yer piksel renginden bulunur (Lab a\*, sonra HSV).
3. **Oku:** Yalnızca kırmızının solu okunur. Okunan bütün rakamlar endekstir (G4'te 5, G16'da 6–7 hane).
   OCR güveni 0,85'in altındaysa endeks dönmez.

## Gelişim süreci

| Aşama | Ne yaptık | Neden değiştirdik |
|---|---|---|
| **1. Sunucu, kural tabanlı** | Büyük bir görsel dil modeli (PaddleOCR-VL, GPU) tam fotoğrafı okudu, endeksi kurallarla seçtik | Seri no ve telefon numarası endeksle karıştı. Her yeni sayaç tipi yeni bir kural istedi |
| **2. Sunucu, YOLO hattı** | Önce YOLO ile tamburu bulduk, sonra yalnızca tamburu okuduk. İkinci okuma ve kurallar kalktı | Okuma basitleşti ve daha güvenilir oldu |
| **3. Mobil** | Hattı Flutter paketine taşıdık. Küçük OCR modelini kendi kırpıntılarımızla ince ayarladık | Sunucu her fotoğrafın ağdan taşınmasını ve yüzlerce eşzamanlı istek için GPU kapasitesi istiyordu. Cihazda bu yük yok. İnce ayarlı küçük model büyük modelden daha doğru okudu |
| **4. Açık kaynak** | Kodu, belgeleri ve modelleri yayımladık | Ultralytics YOLO AGPL-3.0 lisanslı |

Mobil ve sunucu hattı aynı modelleri kullanır. Kesme ve kırmızı sınır kodu Python ile Dart'ta satır satır
aynıdır. Eşdeğerlik ölçülerek doğrulandı.

## Örnekler

Farklı sayaç tipleri ve koşullar: kırmızı çerçeve, kırmızı zemin, soluk kırmızılı karanlık fotoğraf, ön ödemeli elektronik sayaç.

<table>
<tr><td><img src="docs/gorseller/ornek_2.jpg" alt="Endeks 01483" width="420"></td><td><img src="docs/gorseller/ornek_3.jpg" alt="Endeks 20345" width="420"></td></tr>
<tr><td><img src="docs/gorseller/ornek_4.jpg" alt="Endeks 00395, karanlık fotoğraf" width="420"></td><td><img src="docs/gorseller/ornek_5.jpg" alt="Endeks 22104, ön ödemeli sayaç" width="420"></td></tr>
</table>

## Teknolojiler

| Katman | Teknoloji |
|---|---|
| Tambur tespiti | Ultralytics YOLO11s-OBB (PyTorch); mobilde LiteRT (GPU) |
| Görüntü işleme | OpenCV (sunucu), aynı işlemlerin saf Dart karşılığı (mobil) |
| Rakam okuma | PaddleOCR PP-OCRv6 small, ince ayarlı, ONNX Runtime. İsteğe bağlı PaddleOCR-VL (vLLM) |
| Sunucu | Python, FastAPI, Docker |
| Mobil | Flutter, Kotlin (Android) |

## Sonuçlar

Hiçbir eğitime girmemiş saha seti, sahada çekilmiş 146 fotoğraf:

| Ölçü | Değer |
|---|---|
| Tam doğru endeks | **%93,8** |
| Dönen endekslerin doğru olanı (güven eşiğiyle) | %93,2 |
| OCR: ince ayarlı küçük model ve PaddleOCR-VL | %89,0 ve %82,4 (aynı kırpıntılar) |
| Süre | Sunucuda ~0,25 sn (GPU'suz), telefonda ~0,45 sn |

Ayrıntı: [docs/OLCUMLER.md](docs/OLCUMLER.md)

## Hızlı başlangıç

Modeller [Releases](https://github.com/ksglmehmet/Dogalgaz_Sayac_Okuma_Projesi/releases) sayfasındadır:

```bash
python modeller/indir.py --sunucu
```

**Komut satırı:**

```bash
pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu
pip install -e "sunucu[yerel]"
sayac-oku sayac.jpg
```

**HTTP servisi:**

```bash
cd sunucu && cp env.example .env          # .env içine SAYAC_API_KEY yazın
docker compose up -d --build
curl -F foto=@sayac.jpg -H "Authorization: Bearer <anahtar>" http://localhost:30002/sayac-oku
```

**Mobil:** [docs/MOBIL.md](docs/MOBIL.md)

## Depo yapısı

```
sunucu/     Python paketi: okuma hattı, HTTP servisi, komut satırı, testler, Docker
mobil/      Flutter paketi (sayac_okuma_hatti) ve örnek uygulama
egitim/     YOLO ve OCR modellerini kendi verinizle eğitmek
araclar/    Doğruluk ölçümü, yük testi, Python ↔ Dart eşdeğerliği
modeller/   Model kartları ve indirme betiği (dosyalar Releases'te)
docs/       Belgeler
```

**Belgeler:** [Mimari](docs/MIMARI.md) · [Tasarım kararları](docs/TASARIM_KARARLARI.md) ·
[Kurulum](docs/KURULUM.md) · [API](docs/API.md) · [Mobil](docs/MOBIL.md) ·
[Veri ve gizlilik](docs/VERI_VE_GIZLILIK.md)

## Veri

Eğitim fotoğrafları kişisel veri içerebildiği için yayımlanmaz. Bunlar sayaç seri numarası, barkod ve
adres olabilir. Yalnızca eğitilmiş modeller ve yukarıdaki beş örnek paylaşılır. Sorun bildirirken lütfen
gerçek sayaç fotoğrafı eklemeyin.

## Lisans

[AGPL-3.0](LICENSE). Tambur modeli [Ultralytics YOLO](https://github.com/ultralytics/ultralytics) ile
eğitildi. Değiştirilmiş bir sürümü dağıtır ya da ağ üzerinden sunarsanız kaynak kodunu da paylaşmanız
gerekir. Ayrıntı: [docs/LISANS_NOTLARI.md](docs/LISANS_NOTLARI.md)
