"""tambur.py ve yolo.tambur_sec: modelsiz fonksiyonların testleri."""
import io

import numpy as np
import pytest
from PIL import Image

from conftest import KOSELER, mavi_tonlu_resim, sayac_resmi
from sayac_okuma import tambur
from sayac_okuma.yolo import tambur_sec


def test_kesit_yatay_ve_paysiz():
    kesit = tambur.tamburu_kes(sayac_resmi(), KOSELER)
    assert kesit.shape[:2] == (50, 400)                          # uzun kenar yatay, pay yok


def test_dik_kutu_yataya_cevrilir():
    dik = [[100, 100], [150, 100], [150, 500], [100, 500]]       # 50×400 dik kutu
    kesit = tambur.tamburu_kes(np.zeros((600, 800, 3), np.uint8), dik)
    assert kesit.shape[1] > kesit.shape[0]                       # en > boy


def test_kirmizi_sinir_sagda():
    kesit = tambur.tamburu_kes(sayac_resmi(), KOSELER)
    s = tambur.kirmizi_sinir(kesit)
    assert not s["ters"] and abs(s["x"] - 320) <= 6


def test_mutlak_yontem_canli_kirmizi():
    s = tambur.kirmizi_sinir_mutlak(tambur.tamburu_kes(sayac_resmi(), KOSELER))
    assert s["tur"] == "canlı" and abs(s["x"] - 320) <= 6


def test_kirmizi_solda_ters_sayilir():
    kesit = tambur.tamburu_kes(sayac_resmi(kirmizi="sol"), KOSELER)
    s = tambur.kirmizi_sinir(kesit)
    assert s["ters"] is True
    sol = tambur.kirmizinin_solu(kesit, s)                       # çevrilip kırmızının solu kesilir
    assert sol.shape[1] < kesit.shape[1] * 0.85


def test_kirmizi_yok():
    assert tambur.kirmizi_sinir(tambur.tamburu_kes(sayac_resmi(kirmizi="yok"), KOSELER)) is None


def test_goreli_soluk_kirmiziyi_bulur():
    kesit = tambur.tamburu_kes(mavi_tonlu_resim(), KOSELER)
    assert tambur.kirmizi_sinir_mutlak(kesit) is None            # HSV eşiği bulamıyor
    s = tambur.kirmizi_sinir(kesit)                              # karma: göreli buluyor
    assert s["tur"] == "göreli" and not s["ters"] and abs(s["x"] - 320) <= 6


def test_goreli_ters_tambur():
    foto = np.ascontiguousarray(mavi_tonlu_resim()[:, ::-1])     # yatay ayna: kırmızı solda
    kesit = tambur.tamburu_kes(foto, [[300, 200], [700, 200], [700, 250], [300, 250]])
    s = tambur.kirmizi_sinir(kesit)
    assert s["tur"] == "göreli" and s["ters"] is True


def test_goreli_kirmizi_yoksa_none():
    assert tambur.kirmizi_sinir(tambur.tamburu_kes(mavi_tonlu_resim(kirmizi=False), KOSELER)) is None


def test_kirmizinin_solu_sinirdan_once_biter():
    kesit = tambur.tamburu_kes(sayac_resmi(), KOSELER)
    s = tambur.kirmizi_sinir(kesit)
    sol = tambur.kirmizinin_solu(kesit, s)
    assert sol.shape[1] == s["x"] - 2                            # sınırın 2 piksel solu (çerçeve girmesin)


@pytest.mark.parametrize("metin, beklenen", [("015595", "015595"), ("0 1 5", "015"), ("yok", ""), (None, "")])
def test_rakamlar(metin, beklenen):
    assert tambur.rakamlar(metin) == beklenen


def test_exif_yonu_uygulanir():
    im = Image.new("RGB", (40, 20))                              # yatay görsel
    exif = im.getexif()
    exif[0x0112] = 6                                             # EXIF: "90° çevir"
    b = io.BytesIO()
    im.save(b, "JPEG", exif=exif)
    assert tambur.fotograf_ac(b.getvalue()).shape[:2] == (40, 20)   # dikey açıldı


def test_jpeg_geri_acilir():
    import cv2
    kesit = tambur.tamburu_kes(sayac_resmi(), KOSELER)
    geri = cv2.imdecode(np.frombuffer(tambur.jpeg(kesit), np.uint8), cv2.IMREAD_COLOR)
    assert geri.shape == kesit.shape


def test_tambur_sec_en_guvenli():
    kutular = [{"sinif": "tambur", "guven": 0.6, "kose": 1}, {"sinif": "tambur", "guven": 0.9, "kose": 2},
               {"sinif": "barkod", "guven": 0.99, "kose": 3}]
    assert tambur_sec(kutular)["kose"] == 2                      # barkod sınıfı yok sayılır


def test_tambur_sec_esik_alti_yok():
    assert tambur_sec([{"sinif": "tambur", "guven": 0.4, "kose": 1}]) is None
