# Güvenlik politikası

## Açık bildirmek

Bir güvenlik açığı bulduysanız **herkese açık issue açmayın**. GitHub'ın özel bildirim özelliğini
kullanın: depo sayfasında **Security → Report a vulnerability**. Bildirimi aldığımızı kısa sürede
bildirir, düzeltmeyi birlikte planlarız.

Bildirimde açığın türünü, etkilenen dosya/uç noktayı ve yeniden üretme adımlarını yazın. Gerçek sayaç
fotoğrafı ya da kişisel veri eklemeyin.

## Desteklenen sürümler

Yalnızca en son sürüm (`main` ve son Release) güvenlik düzeltmesi alır.

## Kurulum önerileri

- `SAYAC_API_KEY` en az 32 bayt rastgele olsun (`openssl rand -hex 32`); `.env` dosyasını git'e eklemeyin.
- Servisi internete açacaksanız önüne TLS sonlandıran bir ters vekil koyun; anahtar düz HTTP'de açık gider.
- vLLM'i (kullanıyorsanız) ağa açmayın; yalnızca servis konteyneri erişsin.
- CORS'u yalnızca gereken kaynaklara açın (`CORS_IZINLI_KAYNAKLAR`).
- Modelleri yalnızca bu deponun Releases sayfasından indirin ve SHA-256'yı denetleyin (`modeller/indir.py`
  bunu kendisi yapar). `.pt` dosyaları Python pickle içerir: güvenmediğiniz kaynaktan gelen `.pt` dosyasını
  açmayın.
