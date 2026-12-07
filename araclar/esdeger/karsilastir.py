#!/usr/bin/env python3
"""Eşdeğerlik sınaması, 3. adım: Dart hattını (telefon) Python hattıyla (sunucu) karşılaştırır.

Girdi (aynı klasörde): hazirla.py'nin referans.csv'si ve py/*.png; tool/esdeger.dart'ın dart.csv'si,
dart/*.png (JPEG'den önce) ve dart_jpeg/*.png (Dart'ın JPEG 95 gidiş-dönüşünden sonra).
Ölçülenler:
  1) Tambur boyutu, kırmızı sınır, ters, yöntem, kırpıntı eni aynı mı?
  2) Aynı boyuttaki kırpıntılarda piksel farkı.
  3) İnce ayarlı OCR'ın okuması: Python kırpıntısı (OpenCV JPEG 95) ile Dart kırpıntısı; etiket varsa doğruluk.

Kullanım (depo kökünde):  python araclar/esdeger/karsilastir.py degerlendirme/esdeger
"""
import argparse                                 # komut satırı
import csv                                      # CSV okuma
import sys                                      # arama yolu
from pathlib import Path                        # dosya yolları

import cv2                                      # PNG okuma
import numpy as np                              # sayı dizileri

KOK = Path(__file__).resolve().parents[2]       # depo kökü
sys.path.insert(0, str(KOK / "sunucu"))
from sayac_okuma import tambur                  # noqa: E402
from sayac_okuma.ocr import RakamOcr, ctc_coz   # noqa: E402


def oku_csv(yol):
    """CSV'yi no → satır sözlüğüne çevirir."""
    with open(yol, encoding="utf-8") as f:
        return {s["no"]: s for s in csv.DictReader(f, delimiter=";")}


def main():
    ap = argparse.ArgumentParser(description="Dart ve Python hatlarını karşılaştırır.")
    ap.add_argument("klasor", type=Path, help="hazirla.py ve esdeger.dart'ın çıktı klasörü")
    ap.add_argument("--ocr", default=str(KOK / "modeller" / "rakam_ocr.onnx"), help="rakam OCR modeli")
    a = ap.parse_args()
    k = a.klasor
    ref, dart = oku_csv(k / "referans.csv"), oku_csv(k / "dart.csv")
    ortak = [n for n in ref if ref[n]["cx"] and n in dart]   # ikisinde de tambur olanlar
    print(f"tamburlu fotoğraf: {len(ortak)}")

    # 1) Bulgular
    for alan in ("tambur_en", "tambur_boy", "sinir_x", "ters", "tur", "sol_en"):
        ayni = sum(ref[n][alan] == dart[n][alan] for n in ortak)
        print(f"  {alan:11s} aynı: {ayni}/{len(ortak)}")
    fark = [abs(int(ref[n]["sinir_x"]) - int(dart[n]["sinir_x"])) for n in ortak
            if ref[n]["sinir_x"] and dart[n]["sinir_x"]]
    if fark:
        print(f"  sinir_x farkı: ortanca {np.median(fark):.0f}, ≤2 px {sum(f <= 2 for f in fark)}/{len(fark)}, "
              f"en çok {max(fark)}")
    print(f"  kırmızıyı yalnızca bir hattın bulduğu: "
          f"{[n for n in ortak if bool(ref[n]['sinir_x']) != bool(dart[n]['sinir_x'])]}")

    # 2) Piksel farkı
    farklar = []
    for n in ortak:
        pa, pb = k / "py" / f"{n}.png", k / "dart" / f"{n}.png"
        if pa.exists() and pb.exists():
            x, y = cv2.imread(str(pa)), cv2.imread(str(pb))
            if x.shape == y.shape:
                farklar.append(np.abs(x.astype(int) - y.astype(int)).mean())
    if farklar:
        print(f"piksel farkı ({len(farklar)} aynı boyutlu kırpıntı): ortalama {np.mean(farklar):.3f}, "
              f"en çok {np.max(farklar):.3f} (0–255)")

    # 3) OCR okuması
    ocr = RakamOcr(a.ocr)
    okuma = {"python": {}, "dart": {}}
    for n in ortak:
        pa, pb = k / "py" / f"{n}.png", k / "dart_jpeg" / f"{n}.png"
        if pa.exists():                         # Python: sunucu gibi OpenCV JPEG 95
            okuma["python"][n] = ocr.oku(tambur.jpeg(cv2.imread(str(pa))))[0]
        if pb.exists():                         # Dart: kendi JPEG gidiş-dönüşü (PNG olarak saklandı)
            okuma["dart"][n] = ctc_coz(ocr._calistir(cv2.imread(str(pb))))[0]
    etiketli = [n for n in ref if ref[n]["dogru"]]
    if etiketli:
        for hat in ("python", "dart"):
            d = sum(okuma[hat].get(n) == ref[n]["dogru"] for n in etiketli)
            print(f"OCR tam doğru, {hat:6s}: {d}/{len(etiketli)} (%{100 * d / len(etiketli):.1f})")
    farkli = [(n, ref[n]["dogru"], okuma["python"].get(n), okuma["dart"].get(n)) for n in ortak
              if okuma["python"].get(n) != okuma["dart"].get(n)]
    print(f"okuması farklı: {len(farkli)}  (no, etiket, python, dart)")
    for f in farkli[:25]:
        print("  ", f)


if __name__ == "__main__":
    main()
