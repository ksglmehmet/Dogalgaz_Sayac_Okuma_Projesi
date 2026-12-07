# Veri ve gizlilik

## Bu depoda ne var, ne yok

| Var | Yok |
|---|---|
| Kaynak kod, testler, belgeler | Sayaç fotoğrafları (eğitim, doğrulama, sınav) |
| README'deki beş örnek görsel (`docs/gorseller/ornek_*.jpg`): barkod piksellendi, fotoğraf sayacın ön yüzüne kırpıldı, EXIF yok; kalan yazılar marka, model, teknik değerler, tip onay numaraları ve üreticinin baskılı fabrika adresi | |
| Eğitilmiş modeller (GitHub Releases) | Etiket dosyaları ve fotoğraf listeleri |
| Toplu ölçüm sonuçları (oranlar, sayılar) | Fotoğraf başına sonuçlar, dosya adları |
| | Sunucu adresleri, anahtarlar, iç sistemlere ait bilgiler |

Sayaç fotoğrafları **kişisel veri** içerebilir: sayaç seri numarası ve barkodu (aboneye bağlanabilir),
kapı numarası, adres, bazen kişi ya da konut içi görüntü, dosya adlarında tesisat/sözleşme numaraları.
Bu yüzden eğitim verisi yayımlanmaz. Türkiye'de bu tür veriler 6698 sayılı KVKK kapsamındadır; başka
ülkelerde GDPR vb.

Yayımlanan modeller fotoğraf içermez; yalnızca öğrenilmiş ağırlıklardır. Tambur modelinin `.pt`
dosyasındaki eğitim makinesi bilgileri (kullanıcı adı, klasör yolları, git bilgisi) yayından önce
temizlendi ([egitim/yolo/agirlik_temizle.py](../egitim/yolo/agirlik_temizle.py)).

## Kendi verinizle çalışırken

- Fotoğrafları depo içinde tutacaksanız `veri/` klasörünü kullanın; `.gitignore` bu klasörü, bütün
  `*.jpg`/`*.jpeg` dosyalarını, `degerlendirme/` ve `inceleme/` çıktılarını dışarıda tutar.
- `araclar/degerlendir.py` çıktıları dosya adı ve endeks içerir; paylaşmadan önce gözden geçirin.
- Bir sorun bildirirken (issue) gerçek sayaç fotoğrafı eklemeyin. Gerekirse tamburun kırpıntısını
  (`sayac-oku --kaydet` çıktısı) seri no ve barkod görünmeyecek biçimde paylaşın.
- Etiketleme için bulut hizmetleri yerine yerelde çalışan araçları (X-AnyLabeling, CVAT, Label Studio)
  tercih edin.
- Mobil örnek uygulamanın okuma kayıtları tam kareyi saklar; kayıtları telefondan çıkarırken ve
  paylaşırken aynı özeni gösterin.
- Eğittiğiniz modeli yayımlayacaksanız önce `agirlik_temizle.py`'den geçirin.

## Güvenlik açığı bildirimi

[SECURITY.md](../SECURITY.md).
