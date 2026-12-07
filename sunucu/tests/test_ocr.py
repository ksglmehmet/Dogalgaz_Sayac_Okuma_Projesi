"""ocr.py: ön işleme ve CTC çözme (model gerekmez). Mobil paketteki ocr.dart ile aynı kuralları sınar."""
import numpy as np

from sayac_okuma.ocr import OCR_BOY, ctc_coz, on_isle


def olasilik(siniflar, deger=0.9):
    """Her adımda verilen sınıfa yüksek olasılık veren [adım, 11] dizi."""
    o = np.full((len(siniflar), 11), (1 - deger) / 10, np.float32)
    for t, s in enumerate(siniflar):
        o[t, s] = deger
    return o


def test_ctc_bos_ve_tekrar_atilir():
    # sınıf 1 = '0', 2 = '1'; 0 = boş. "0 0 _ 0 1 1" → "001"
    assert ctc_coz(olasilik([1, 1, 0, 1, 2, 2]))[0] == "001"


def test_ctc_guven_ortalama():
    o = olasilik([3, 0, 4])
    o[2, 4] = 0.5                                               # ikinci rakamın olasılığı düşük
    metin, guven = ctc_coz(o)
    assert metin == "23" and abs(guven - 0.7) < 1e-6


def test_ctc_bos_cikti():
    assert ctc_coz(olasilik([0, 0, 0])) == ("", 0.0)


def test_on_isle_boyut_ve_aralik():
    x = on_isle(np.full((30, 200, 3), 255, np.uint8))           # 30 boy, 200 en
    assert x.shape == (1, 3, OCR_BOY, 320)                      # en = ceil(48 × 200 / 30) = 320
    assert np.allclose(x, 1.0)                                  # 255 → 1


def test_on_isle_bgr_rgb_cevrilir():
    bgr = np.zeros((48, 48, 3), np.uint8)
    bgr[..., 2] = 255                                           # BGR'de kırmızı kanal
    x = on_isle(bgr)
    assert np.allclose(x[0, 0], 1.0) and np.allclose(x[0, 2], -1.0)   # RGB: ilk kanal kırmızı
