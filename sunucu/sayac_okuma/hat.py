"""Okuma hattı: fotoğraf → YOLO (tamburu bul) → düz kes → kırmızı sınır → kırmızının solu → OCR → endeks.

HTTP servisi (api.py) ve komut satırı (cli.py, araclar/degerlendir.py) aynı fonksiyonları kullanır;
böylece "servis ne okuduysa yerel araç da onu okur".

İki parça:
  1. tambur_hazirla(): işlemci işi (fotoğrafı açma, YOLO, kesme, kırmızı sınır). Servis bunu ayrı iş
     parçacığında çalıştırır ki olay döngüsü tıkanmasın.
  2. sonuclandir(): OCR ve karar (eşzamansız; vLLM ağ üzerinden çağrılabilir).

İş kuralları (docs/TASARIM_KARARLARI.md):
  - Belirsizse reddet: tambur ya da kırmızı alan bulunamazsa endeks null + uyarı; tahmin yapılmaz.
  - Kırmızı bulunamazsa OCR hiç yapılmaz (ondalık haneler endekse karışmasın).
  - Tek okuma: kırmızının solu bir kez okunur; okunan BÜTÜN rakamlar endekstir (G4'te 5, G16'da 6–7 hane).
"""
import asyncio                                  # komut satırında eşzamansız OCR'ı çalıştırmak için
import time                                     # süre ölçmek için

from . import tambur                            # kesme, kırmızı sınır, rakam ayıklama
from .yolo import tambur_sec                    # en güvenli tamburu seçmek

# Endeks okunamadığında dönen uyarılar (cevaptaki "uyari" alanı)
TAMBUR_BULUNAMADI = "tambur_bulunamadi"         # YOLO tambur bulamadı (güven < eşik)
ONDALIK_ALAN_BULUNAMADI = "ondalik_alan_bulunamadi"   # tamburda kırmızı (ondalık) alan bulunamadı; OCR yapılmadı
ENDEKS_OKUNAMADI = "endeks_okunamadi"           # OCR hiç rakam okumadı
DUSUK_OCR_GUVENI = "dusuk_ocr_guveni"           # OCR güveni eşiğin altında (eşik verildiyse; varsayılan kapalı)


def sn(t0):
    """t0'dan bu yana geçen süre, saniye (3 basamak)."""
    return round(time.perf_counter() - t0, 3)


def tambur_hazirla(veri, bulucu, en_az_guven=0.50):
    """İşlemci işi: fotoğrafı açar, YOLO'yu çalıştırır, en güvenli tamburu kesip kırmızı sınırı bulur.

    veri: fotoğraf baytları. bulucu: yolo.TamburBulucu (ya da testte aynı arayüzlü sahte nesne).
    Döner: bulgu sözlüğü. "kesit" ve "sol" görüntüleri yalnızca inceleme içindir (cevaba girmez).
    """
    bulgu = {}                                                   # adım bulguları
    t0 = time.perf_counter()
    foto = tambur.fotograf_ac(veri)                              # EXIF yönü uygulanmış fotoğraf (BGR)
    kutular = bulucu.bul(foto)                                   # YOLO kutuları (güveni 0,25 üstü)
    secilen = tambur_sec(kutular, en_az_guven)                   # en güvenli tambur ya da None
    bulgu["kutular"] = [{"sinif": k["sinif"], "guven": k["guven"]} for k in kutular]   # köşesiz özet
    bulgu["yolo_sn"] = sn(t0)                                    # açma + YOLO süresi
    if secilen is None:                                          # tambur yok
        return bulgu
    bulgu["guven"] = secilen["guven"]
    bulgu["kose"] = secilen["kose"]                              # 4 köşe (fotoğraf pikseli)

    t0 = time.perf_counter()
    kesit = tambur.tamburu_kes(foto, secilen["kose"])            # düzleştirilmiş tambur
    bulgu["kesit"] = kesit
    bulgu["tambur_px"] = [kesit.shape[1], kesit.shape[0]]        # [en, boy]
    sinir = tambur.kirmizi_sinir(kesit)                          # kırmızı sınır (renkten) ya da None
    bulgu["sinir"] = sinir
    if sinir:                                                    # sınır bulunduysa
        sol = tambur.kirmizinin_solu(kesit, sinir)               # OCR'a gidecek parça
        bulgu["sol"] = sol
        bulgu["sol_jpeg"] = tambur.jpeg(sol)                     # JPEG 95 (OCR modeli bu izle eğitildi)
    bulgu["sinir_sn"] = sn(t0)                                   # kesme + sınır süresi
    return bulgu


async def sonuclandir(bulgu, ocr_oku, adimlar, en_az_ocr_guven=0.0):
    """OCR ve karar. ocr_oku: async fonksiyon, jpeg → (metin, güven ya da None).

    en_az_ocr_guven > 0 ise OCR güveni bunun altındaki okuma reddedilir (endeks null, "dusuk_ocr_guveni").
    Yalnızca güven veren motorda (ONNX) uygulanır. adimlar listesine yapılan işleri ekler.
    Döner: (endeks, uyari, teşhis).
    """
    teshis = {"kutular": bulgu["kutular"], "ocr_ham": None}

    if "guven" not in bulgu:                                     # tambur bulunamadı
        adimlar.append({"ad": "tambur_tespiti", "aciklama": "YOLO tambur bulamadı.",
                        "kutular": bulgu["kutular"], "sure_sn": bulgu["yolo_sn"]})
        return None, TAMBUR_BULUNAMADI, teshis
    adimlar.append({"ad": "tambur_tespiti", "aciklama": f"YOLO tamburu buldu (güven {bulgu['guven']}).",
                    "guven": bulgu["guven"], "tambur_px": bulgu["tambur_px"], "sure_sn": bulgu["yolo_sn"]})

    sinir = bulgu["sinir"]
    if sinir is None:                                            # kırmızı bulunamadı: OCR yapılmaz
        adimlar.append({"ad": "kirmizi_sinir", "aciklama": "Kırmızı (ondalık) alan bulunamadı; OCR yapılmadı.",
                        "sure_sn": bulgu["sinir_sn"]})
        return None, ONDALIK_ALAN_BULUNAMADI, teshis
    adimlar.append({"ad": "kirmizi_sinir",
                    "aciklama": f"Kırmızı alan {sinir['x']}. sütunda başlıyor (yöntem: {sinir['tur']})"
                                + ("; tambur ters gelmişti, çevrildi." if sinir["ters"] else "."),
                    "sutun": sinir["x"], "tur": sinir["tur"], "ters": sinir["ters"], "sure_sn": bulgu["sinir_sn"]})

    t0 = time.perf_counter()                                     # kırmızının solunu tek kez oku
    metin, guven = await ocr_oku(bulgu["sol_jpeg"])
    teshis["ocr_ham"] = metin
    endeks = tambur.rakamlar(metin)                              # okunan bütün rakamlar = endeks
    adim = {"ad": "ocr", "aciklama": f"Kırmızının solu okundu: {len(endeks)} hane.",
            "okunan": metin[:100], "sure_sn": sn(t0)}
    if guven is not None:                                        # ONNX motoru güven verir, VL vermez
        adim["ocr_guven"] = round(guven, 3)
    adimlar.append(adim)
    if not endeks:                                               # rakam okunmadı
        return None, ENDEKS_OKUNAMADI, teshis
    if guven is not None and guven < en_az_ocr_guven:            # belirsiz okuma: reddet
        return None, DUSUK_OCR_GUVENI, teshis
    return endeks, None, teshis


def cevap_olustur(adimlar, endeks, uyari, baslangic, teshis=None):
    """Servisin cevabı: önce sonuç alanları, sonra adımlar (sıra numaralı). teshis verilirse sona eklenir."""
    adimlar.append({"ad": "karar", "aciklama": f"Endeks {endeks}." if endeks else f"Endeks yok: {uyari}.",
                    "endeks": endeks, "uyari": uyari})
    cevap = {
        "endeks": endeks,                                        # bulunamazsa null
        "uyari": uyari,                                          # null ya da nedeni
        "sure_sn": round(time.perf_counter() - baslangic, 2),
        "adimlar": [{"adim": i, **a} for i, a in enumerate(adimlar, 1)],
    }
    if teshis is not None:                                       # teşhis modu: YOLO kutuları ve OCR ham metni
        cevap["teshis"] = teshis
    return cevap


class Okuyucu:
    """Sunucusuz okuma (komut satırı ve ölçüm araçları için): YOLO + ince ayarlı ONNX OCR, aynı süreçte."""

    def __init__(self, yolo_modeli, ocr_modeli, yolo_gorsel=1024, yolo_cihaz="cpu", en_az_guven=0.50,
                 en_az_ocr_guven=0.0):
        from .ocr import RakamOcr               # onnxruntime yalnızca burada gerekir
        from .yolo import TamburBulucu          # ultralytics yalnızca burada gerekir
        self.bulucu = TamburBulucu(yolo_modeli, gorsel=yolo_gorsel, cihaz=yolo_cihaz)
        self.ocr = RakamOcr(ocr_modeli)
        self.en_az_guven = en_az_guven
        self.en_az_ocr_guven = en_az_ocr_guven
        # Tek, kalıcı olay döngüsü: her fotoğrafta asyncio.run() yeni döngü açar; Windows'ta yüzlerce
        # fotoğraftan sonra yuvalar tükenir (WinError 10055).
        self._dongu = asyncio.new_event_loop()

    async def _ocr_oku(self, jpeg):
        return self.ocr.oku(jpeg)               # işlemcide, beklemeden

    def oku(self, veri, teshis=False):
        """Fotoğraf baytlarını okur. Döner: (cevap sözlüğü, bulgu). Cevap servisin cevabıyla aynı biçimdedir."""
        baslangic = time.perf_counter()
        adimlar = [{"ad": "dosya_kontrolu", "aciklama": "Dosya okundu.", "bayt": len(veri)}]
        bulgu = tambur_hazirla(veri, self.bulucu, self.en_az_guven)
        endeks, uyari, t = self._dongu.run_until_complete(
            sonuclandir(bulgu, self._ocr_oku, adimlar, self.en_az_ocr_guven))
        return cevap_olustur(adimlar, endeks, uyari, baslangic, t if teshis else None), bulgu
