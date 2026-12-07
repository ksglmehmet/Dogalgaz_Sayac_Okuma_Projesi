# Değişiklikler

## Yayımlanmamış

- OCR güven eşiği: `yukle(ocrEnAzGuven: 0.85)`; güveni altındaki okuma `OkumaDurumu.dusukOcrGuveni` döner (sunucuyla aynı kural).

## 1.0.0

İlk açık kaynak sürüm.

- Kırmızı sınır "karma": önce göreli yöntem (Lab a*, tamburun kendi içinde; `tur: 'göreli'`), bulamazsa mutlak
  yöntem (HSV, canlı / soluk). Mavi/yeşil tonlu ya da soluk kırmızıda ondalıkların endekse karışması azalır.
  Ölçüm (834 fotoğraf, tam doğru endeks): 788 → 809; yapay mavi tonda 679 → 743. Yeni: `kirmiziSinirGoreli`,
  `kirmiziSinirMutlak`, `labLA` (OpenCV BGR2LAB'ın L ve a*'ı, ±1).
- Dikdörtgen YOLO girdisi: model `[1, 3, H, W]` olabilir. İsteğe bağlı şerit modeli
  `SayacOkuyucu.yukle(seritYoloVarlik: ...)`; `kareOku` onu kullanır (`seritYolo: false` ile fotoğraf modeli).
- `kareyiJpegYap(kare)`: canlı kamera karesinin tamamını dik ve JPEG 95 olarak verir (kareyi saklamak için).
- Örnek uygulama: okuma kayıtları (Doğru / Yanlış, `Download/SayacOkuma/`), 30/15 kare/sn, kesinleşme ölçümü.
- Android paket adı: `io.github.ksglmehmet.sayac_okuma_hatti`.

## 0.2.0 (iç sürüm)

- `pilDurumu()` / `PilDurumu`: pilden çekilen anlık akım (mA), gerilim, doluluk, şarj durumu.
- Canlı mod pil için güncellendi: kesinleşince ve 15 sn tambur yokken kamera durur, bulanık seçimde YOLO çalışmaz.

## 0.1.0 (iç sürüm)

- Hat: YOLO (tambur, LiteRT, GPU / CPU) → düz kesme → kırmızı sınır → kırmızının solu → JPEG 95 → OCR
  (ONNX Runtime, yalnızca rakam).
- `SayacOkuyucu.yukle()` / `baytlardanYukle()`, `fotografOku()`, `kareOku()`, `kapat()`; `netlik()`, `titret()`.
- YOLO girdi boyu ve sınıf sayısı modelden okunur; model biçimi yüklemede denetlenir.
