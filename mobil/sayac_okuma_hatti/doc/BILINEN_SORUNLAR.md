# Bilinen sorunlar ve açık konular

| Konu | Durum |
|---|---|
| **Hedef el terminalinde (Zebra TC27) denenmedi** | Bütün süreler ve GPU davranışı bir Android telefonda (Redmi Note 10S) ölçüldü. Başka cihazın GPU'su delegeyi açamazsa paket işlemciye geçer (`bilgi`'de yazar); süre uzar |
| **8 bit YOLO (w8a32, ~10 MB) telefonda çalışmıyor** | İlk çalıştırmada LiteRT `input tensor 230 lacks data` hatası (Redmi Note 10S, LiteRT 1.4.0); bilgisayarda aynı model çalışıyor. Neden doğrulanmadı. Şimdilik fp32 (~39 MB) |
| **Uygulama boyutu** | İki model ~60 MB; APK'da ONNX Runtime ve LiteRT kütüphaneleriyle birlikte ~119 MB (yalnızca arm64) |
| **Süreç öldürülünce yeniden yükleme** | Android (özellikle MIUI gibi pil tasarrufu sert olan sistemler) arka plandaki süreci öldürürse modeller yeniden yüklenir (birkaç saniye) |
| **İstek sırası** | Okuyucu istekleri sırayla işler; okuma sürerken gönderilen kareler kuyrukta bekler. Canlı modda bir okuma bitmeden yenisini göndermeyin |
| **Endeksin doğruluğu** | Saha setinde ~%94 tam doğru. Yarım dönmüş çark, kirli cam, yansıma ve bulanıklık okuma hatası yapabilir. Okunan endeks okuyucuya gösterilip onaylatılmalı; önceki endeksten küçük olmaması gibi iş kuralları uygulamada |
| **Yalnızca Android** | iOS desteği yok (JPEG ve titreşim Android koduyla) |
| **Lisans** | Paket, örnek uygulama ve modeller AGPL-3.0'dır. Tambur modeli Ultralytics YOLO11 ile eğitildi; Ultralytics eğitilen ağırlıkları da AGPL kapsamında sayar. Uygulamanızı dağıtırken (APK, şirket cihazları dahil) kaynak kodunu sunma yükümlülüğü doğabilir: depo kökündeki `docs/LISANS_NOTLARI.md`. Diğer bileşenler: PaddleOCR (Apache-2.0), ONNX Runtime (MIT), LiteRT / tflite_flutter (Apache-2.0) |
