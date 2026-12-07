# HTTP API

Sunucu çalışırken etkileşimli belge: `http://<sunucu>:30002/docs` (Swagger arayüzü).

## `POST /sayac-oku`

Bir sayaç fotoğrafından endeksi okur.

| | |
|---|---|
| Başlık | `Authorization: Bearer <SAYAC_API_KEY>` |
| Gövde | `multipart/form-data`, alan adı `foto` (JPEG, PNG …; en çok 15 MB) |
| Sorgu | `ham=true` (isteğe bağlı): teşhis modu. Süre sınırı uygulanmaz, cevabın sonuna `teshis` eklenir |

```bash
curl -F foto=@sayac.jpg -H "Authorization: Bearer $SAYAC_API_KEY" http://localhost:30002/sayac-oku
```

```python
import requests
r = requests.post("http://localhost:30002/sayac-oku",
                  files={"foto": open("sayac.jpg", "rb")},
                  headers={"Authorization": f"Bearer {anahtar}"}, timeout=10)
print(r.json()["endeks"])
```

### Cevap (200)

```json
{
  "endeks": "015595",
  "uyari": null,
  "sure_sn": 0.31,
  "adimlar": [
    {"adim": 1, "ad": "dosya_kontrolu", "aciklama": "Dosya alındı; geçerli bir görsel.", "bayt": 412345, "boyut_px": [1536, 2048]},
    {"adim": 2, "ad": "tambur_tespiti", "aciklama": "YOLO tamburu buldu (güven 0.915).", "guven": 0.915, "tambur_px": [413, 72], "sure_sn": 0.204},
    {"adim": 3, "ad": "kirmizi_sinir", "aciklama": "Kırmızı alan 286. sütunda başlıyor (yöntem: göreli).", "sutun": 286, "tur": "göreli", "ters": false, "sure_sn": 0.004},
    {"adim": 4, "ad": "ocr", "aciklama": "Kırmızının solu okundu: 6 hane.", "okunan": "015595", "ocr_guven": 0.998, "sure_sn": 0.012},
    {"adim": 5, "ad": "karar", "aciklama": "Endeks 015595.", "endeks": "015595", "uyari": null}
  ]
}
```

| Alan | Anlamı |
|---|---|
| `endeks` | Kırmızının solundaki bütün rakamlar (metin; baştaki sıfırlar korunur). Okunamadıysa `null` |
| `uyari` | `null` ya da endeksin neden dönmediği (aşağıda) |
| `sure_sn` | Servisin bu istekte harcadığı süre |
| `adimlar` | Servisin bu fotoğrafta yaptığı işler, sırasıyla. Bir yanlışın hangi adımdan geldiğini sonradan görmek için |
| `adimlar[].tur` | Kırmızı sınırı bulan yöntem: `göreli` (Lab a\*), `canlı` / `soluk` (HSV) |
| `adimlar[].ters` | Tambur 180° ters kesilmişti ve çevrildi |
| `adimlar[].ocr_guven` | OCR güveni (0–1); yalnızca `onnx` motorunda |

| `uyari` | Ne zaman | İstemci ne yapmalı |
|---|---|---|
| `tambur_bulunamadi` | YOLO tambur bulamadı (güven < `YOLO_GUVEN`) | Yeniden çek (yakın, düz, gölgesiz) ya da elle gir |
| `ondalik_alan_bulunamadi` | Tamburda kırmızı alan bulunamadı; OCR yapılmadı | Yeniden çek (flaşsız, yansımasız) ya da elle gir |
| `endeks_okunamadi` | OCR hiç rakam okumadı | Yeniden çek ya da elle gir |
| `dusuk_ocr_guveni` | OCR güveni `OCR_EN_AZ_GUVEN`'in altında (yalnızca eşik verildiyse) | Yeniden çek ya da elle gir |

Teşhis modunda (`ham=true`) ek alan: `teshis: {kutular: [{sinif, guven}], ocr_ham: "..."}`.

### Hata kodları

| Kod | Neden | İstemci ne yapmalı |
|---|---|---|
| 400 | Dosya boş ya da görsel değil | Dosyayı denetle |
| 401 | Anahtar yok ya da yanlış | Anahtarı denetle |
| 413 | Dosya `EN_BUYUK_DOSYA`'dan büyük | Fotoğrafı küçült |
| 502 | OCR modeline (vLLM) ulaşılamadı | Biraz sonra tekrar dene |
| 503 | Servis meşgul (kabul kapısı dolu); `Retry-After: 1` | 1 sn sonra tekrar dene |
| 504 | İstek `ISTEK_SURE_SINIRI` (6 sn) içinde bitmedi | Tekrar dene |

İstemci 503 ve 504'te birkaç kez (ör. 3) artan aralıkla tekrar denemelidir.

**Endeksin doğruluğunu servis denetlemez.** Önceki endeksten küçük olmaması, hane sayısının sayaç tipine
uyması gibi iş kuralları istemcinindir; okunan endeksin saha okuyucusuna gösterilip onaylatılması önerilir.

## `GET /health`

Anahtar istemez. Servis ayaktaysa `{"durum": "ok", "surum": "1.0.0"}`. Modeller açılışta yüklenir;
yüklenemezse servis hiç açılmaz, bu yüzden 200 cevabı modellerin hazır olduğunu da gösterir.
