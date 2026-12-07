"""HTTP servisinin testleri. YOLO ve OCR modeli gerekmez: ikisi de sahte nesneyle değiştirilir.

Çalıştırma (sunucu/ klasöründe): pip install -e ".[test]" && pytest -q
"""
import asyncio

import httpx
import pytest
from fastapi.testclient import TestClient

from conftest import KOSELER, SahteBulucu, jpeg_bayt, sayac_resmi
from sayac_okuma import api, ayarlar

ANAHTAR = {"Authorization": "Bearer test"}      # testteki API anahtarı (conftest SAYAC_API_KEY=test)


@pytest.fixture
def istemci(monkeypatch):
    """Sahte YOLO (tek tambur, güven 0.9) ve sahte OCR ("015595", güven 0.97) ile servis."""
    cagrilar = []                                                # OCR'a giden görüntüler

    async def sahte_ocr(jpeg):
        cagrilar.append(jpeg)
        return "015595", 0.97

    monkeypatch.setattr(ayarlar, "SAYAC_API_KEY", "test")
    monkeypatch.setattr(api, "bulucu", SahteBulucu([("tambur", 0.9, KOSELER)]))
    monkeypatch.setattr(api, "ocr_oku", sahte_ocr)
    with TestClient(api.app) as c:
        c.cagrilar = cagrilar
        yield c


def gonder(c, foto, **k):
    """Fotoğrafı servise gönderir."""
    return c.post("/sayac-oku", files={"foto": ("s.jpg", jpeg_bayt(foto), "image/jpeg")}, headers=ANAHTAR, **k)


def test_endeks_kirmizinin_solundan(istemci):
    cevap = gonder(istemci, sayac_resmi()).json()
    assert cevap["endeks"] == "015595" and cevap["uyari"] is None
    assert len(istemci.cagrilar) == 1                            # tek OCR
    assert [a["ad"] for a in cevap["adimlar"]] == ["dosya_kontrolu", "tambur_tespiti", "kirmizi_sinir", "ocr", "karar"]
    assert [a["adim"] for a in cevap["adimlar"]] == [1, 2, 3, 4, 5]
    assert cevap["adimlar"][3]["ocr_guven"] == 0.97
    assert "teshis" not in cevap


def test_kirmizi_yoksa_ocr_yok(istemci):
    cevap = gonder(istemci, sayac_resmi(kirmizi="yok")).json()
    assert cevap["endeks"] is None and cevap["uyari"] == "ondalik_alan_bulunamadi"
    assert istemci.cagrilar == []                                # OCR yapılmadı


def test_tambur_yoksa(istemci, monkeypatch):
    monkeypatch.setattr(api, "bulucu", SahteBulucu([]))
    cevap = gonder(istemci, sayac_resmi()).json()
    assert cevap["endeks"] is None and cevap["uyari"] == "tambur_bulunamadi"


def test_dusuk_guvenli_tambur_secilmez(istemci, monkeypatch):
    monkeypatch.setattr(api, "bulucu", SahteBulucu([("tambur", 0.3, KOSELER)]))
    assert gonder(istemci, sayac_resmi()).json()["uyari"] == "tambur_bulunamadi"


def test_ocr_rakamsizsa(istemci, monkeypatch):
    async def bos(jpeg):
        return "OCR yok", None
    monkeypatch.setattr(api, "ocr_oku", bos)
    cevap = gonder(istemci, sayac_resmi()).json()
    assert cevap["endeks"] is None and cevap["uyari"] == "endeks_okunamadi"


def test_dusuk_ocr_guveni_esik_verilince_reddedilir(istemci, monkeypatch):
    monkeypatch.setattr(ayarlar, "OCR_EN_AZ_GUVEN", 0.99)       # sahte OCR'ın güveni 0.97
    cevap = gonder(istemci, sayac_resmi()).json()
    assert cevap["endeks"] is None and cevap["uyari"] == "dusuk_ocr_guveni"


def test_varsayilan_esik_085_ustu_gecer(istemci):
    assert ayarlar.OCR_EN_AZ_GUVEN == 0.85                       # varsayılan eşik
    assert gonder(istemci, sayac_resmi()).json()["endeks"] == "015595"   # sahte OCR güveni 0.97


def test_esik_sifirsa_guven_bakilmaz(istemci, monkeypatch):
    async def dusuk(jpeg):
        return "015595", 0.10
    monkeypatch.setattr(api, "ocr_oku", dusuk)
    monkeypatch.setattr(ayarlar, "OCR_EN_AZ_GUVEN", 0.0)          # 0 = kapalı
    assert gonder(istemci, sayac_resmi()).json()["endeks"] == "015595"


def test_ham_modunda_teshis(istemci):
    cevap = gonder(istemci, sayac_resmi(), params={"ham": "true"}).json()
    assert cevap["teshis"]["ocr_ham"] == "015595"
    assert cevap["teshis"]["kutular"] == [{"sinif": "tambur", "guven": 0.9}]


def test_anahtarsiz_401(istemci):
    r = istemci.post("/sayac-oku", files={"foto": ("s.jpg", jpeg_bayt(sayac_resmi()), "image/jpeg")})
    assert r.status_code == 401


def test_yanlis_anahtar_401(istemci):
    r = istemci.post("/sayac-oku", files={"foto": ("s.jpg", jpeg_bayt(sayac_resmi()), "image/jpeg")},
                     headers={"Authorization": "Bearer yanlis"})
    assert r.status_code == 401


def test_gorsel_olmayan_400(istemci):
    r = istemci.post("/sayac-oku", files={"foto": ("s.jpg", b"merhaba", "image/jpeg")}, headers=ANAHTAR)
    assert r.status_code == 400


def test_bos_dosya_400(istemci):
    r = istemci.post("/sayac-oku", files={"foto": ("s.jpg", b"", "image/jpeg")}, headers=ANAHTAR)
    assert r.status_code == 400


def test_buyuk_dosya_413(istemci, monkeypatch):
    monkeypatch.setattr(ayarlar, "EN_BUYUK_DOSYA", 10)
    assert gonder(istemci, sayac_resmi()).status_code == 413


def test_model_kapaliysa_502(istemci, monkeypatch):
    async def kapali(jpeg):
        raise httpx.ConnectError("yok")
    monkeypatch.setattr(api, "ocr_oku", kapali)
    assert gonder(istemci, sayac_resmi()).status_code == 502


def test_sure_siniri_504(istemci, monkeypatch):
    async def yavas(jpeg):
        await asyncio.sleep(1)
        return "1", None
    monkeypatch.setattr(api, "ocr_oku", yavas)
    monkeypatch.setattr(ayarlar, "ISTEK_SURE_SINIRI", 0.2)
    assert gonder(istemci, sayac_resmi()).status_code == 504


def test_kapi_doluysa_503(istemci, monkeypatch):
    monkeypatch.setattr(ayarlar, "KUYRUK_BEKLEME_SN", 0.05)
    monkeypatch.setattr(api, "kapi", asyncio.Semaphore(0))       # bütün yerler dolu
    r = gonder(istemci, sayac_resmi())
    assert r.status_code == 503 and r.headers["Retry-After"] == "1"


def test_health(istemci):
    assert istemci.get("/health").json()["durum"] == "ok"


def test_anahtarsiz_servis_acilmaz(monkeypatch):
    monkeypatch.setattr(ayarlar, "SAYAC_API_KEY", "")
    monkeypatch.setattr(api, "bulucu", SahteBulucu([]))
    with pytest.raises(RuntimeError, match="SAYAC_API_KEY"):
        with TestClient(api.app):
            pass
