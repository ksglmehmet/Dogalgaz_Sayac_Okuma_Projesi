#!/usr/bin/env python3
"""Eşdeğerlik sınaması, 1. adım: Python referansı. Telefon hattı (Dart) sunucu hattıyla (Python) aynı mı?

Her fotoğrafta:
  1) YOLO'nun LiteRT (.tflite) modelini ultralytics OLMADAN çalıştırır ve ham çıktısını elle çözer
     (Dart paketinin yaptığının aynısı: letterbox → model → en güvenli tambur).
  2) Bulunan kutuyu sunucunun kendi koduyla (sunucu/sayac_okuma/tambur.py) keser, kırmızı sınırı bulur.
  3) Kutuyu tam hassasiyetle ve bulguları referans.csv'ye, OCR'a gidecek kırpıntıyı (JPEG'den önce) PNG'ye yazar.

Sonra 2. adım (Dart): mobil/sayac_okuma_hatti klasöründe  dart run tool/esdeger.dart <cikti klasörü>
     aynı kutularla aynı adımları Dart koduyla yapar (dart.csv, dart/, dart_jpeg/).
Sonra 3. adım: python araclar/esdeger/karsilastir.py <cikti klasörü>

Kullanım (depo kökünde):
  pip install ai-edge-litert            # LiteRT çalıştırıcı (TensorFlow gerekmez)
  python araclar/esdeger/hazirla.py veri/saha_seti --cikti degerlendirme/esdeger
  # etiketler varsa (klasörde etiketler.csv: dosya;endeks) OCR doğruluğu da karşılaştırılır

Ölçüm (834 fotoğraf): kesilen tambur boyutu 833/833 aynı; kırmızı sınır 768/833 aynı ve 833/833'te ≤2 piksel;
tam doğru endeks Python 795, Dart 791 (docs/OLCUMLER.md).
"""
import argparse                                 # komut satırı argümanları
import csv                                      # referans.csv
import math                                     # cos, sin
import sys                                      # arama yolu
from pathlib import Path                        # dosya yolları

import cv2                                      # boyutlandırma, PNG yazma
import numpy as np                              # sayı dizileri

KOK = Path(__file__).resolve().parents[2]       # depo kökü
sys.path.insert(0, str(KOK / "sunucu"))
from sayac_okuma import tambur                  # sunucunun kesme ve kırmızı sınır kodu (aynısı)  # noqa: E402

GUVEN = 0.50                                    # tambur sayılacak en az güven (paketteki yoloGuven)
UZANTILAR = {".jpg", ".jpeg", ".png"}


def letterbox(bgr, en, boy):
    """Ultralytics LetterBox: oranı koru, en × boy'a sığdır, gri (114) ile doldur, ortala."""
    h, w = bgr.shape[:2]                        # fotoğrafın boyu ve eni
    r = min(boy / h, en / w)                    # sığdırma oranı
    nw, nh = round(w * r), round(h * r)         # yeni boyut
    im = cv2.resize(bgr, (nw, nh), interpolation=cv2.INTER_LINEAR) if (nw, nh) != (w, h) else bgr
    dw, dh = (en - nw) / 2, (boy - nh) / 2      # iki yandaki dolgu
    ust, alt = round(dh - 0.1), round(dh + 0.1) # ultralytics'in yuvarlaması
    sol, sag = round(dw - 0.1), round(dw + 0.1)
    im = cv2.copyMakeBorder(im, ust, alt, sol, sag, cv2.BORDER_CONSTANT, value=(114, 114, 114))
    return im, r, sol, ust


def etiketler(klasor):
    """Klasördeki etiketler.csv varsa dosya → endeks; yoksa boş."""
    yol = klasor / "etiketler.csv"
    if not yol.exists():
        return {}
    with open(yol, encoding="utf-8-sig") as f:
        return {s["dosya"]: (s.get("endeks") or "").strip() for s in csv.DictReader(f, delimiter=";")}


def main():
    ap = argparse.ArgumentParser(description="Eşdeğerlik sınaması: Python referansı.")
    ap.add_argument("klasor", type=Path, help="fotoğraf klasörü")
    ap.add_argument("--model", default=str(KOK / "modeller" / "tambur_yolo.tflite"), help="YOLO LiteRT modeli")
    ap.add_argument("--cikti", type=Path, default=KOK / "degerlendirme" / "esdeger", help="çıktı klasörü")
    a = ap.parse_args()
    from ai_edge_litert.interpreter import Interpreter   # LiteRT çalıştırıcı

    (a.cikti / "py").mkdir(parents=True, exist_ok=True)
    yolo = Interpreter(a.model, num_threads=4)
    yolo.allocate_tensors()
    giris, cikis = yolo.get_input_details()[0], yolo.get_output_details()[0]
    _, _, boy, en = giris["shape"]              # girdi [1, 3, boy, en]
    etiket = etiketler(a.klasor)
    fotolar = sorted(f for f in a.klasor.iterdir() if f.suffix.lower() in UZANTILAR)
    satirlar = []
    for i, yol in enumerate(fotolar, 1):
        no = f"f{i:05d}"                        # kısa kimlik (dosya adları kişisel veri içerebilir)
        bgr = tambur.fotograf_ac(yol.read_bytes())   # EXIF uygulanmış fotoğraf (sunucudaki gibi)
        im, r, sol, ust = letterbox(bgr, en, boy)
        x = im[:, :, ::-1].astype(np.float32).transpose(2, 0, 1)[None] / 255.0   # BGR→RGB, kanal önce, 0–1
        yolo.set_tensor(giris["index"], np.ascontiguousarray(x))
        yolo.invoke()
        o = yolo.get_tensor(cikis["index"])[0]  # [4 + sınıf + 1, N]: x, y, w, h (0–1), sınıf güvenleri, açı
        j = int(o[4].argmax())                  # tambur (sınıf 0) güveni en yüksek aday
        satir = {"no": no, "dosya": yol.name, "dogru": etiket.get(yol.name, ""), "yol": str(yol.resolve()),
                 "guven": float(o[4, j])}
        if o[4, j] >= GUVEN:                    # tambur bulunduysa
            cx, cy = (o[0, j] * en - sol) / r, (o[1, j] * boy - ust) / r   # fotoğraf pikseline çevir
            w, h, aci = o[2, j] * en / r, o[3, j] * boy / r, float(o[-1, j])
            satir.update({"cx": repr(float(cx)), "cy": repr(float(cy)), "w": repr(float(w)), "h": repr(float(h)),
                          "aci": repr(aci)})
            c, s = math.cos(aci), math.sin(aci) # köşeler (ultralytics xywhr2xyxyxyxy)
            v1, v2 = np.array([w / 2 * c, w / 2 * s]), np.array([-h / 2 * s, h / 2 * c])
            m = np.array([cx, cy])
            kose = np.array([m + v1 + v2, m + v1 - v2, m - v1 - v2, m - v1 + v2], dtype=np.float32)
            kesit = tambur.tamburu_kes(bgr, kose)
            satir.update({"tambur_en": kesit.shape[1], "tambur_boy": kesit.shape[0]})
            sinir = tambur.kirmizi_sinir(kesit)
            if sinir:
                parca = tambur.kirmizinin_solu(kesit, sinir)
                satir.update({"sinir_x": sinir["x"], "ters": sinir["ters"], "tur": sinir["tur"], "sol_en": parca.shape[1]})
                cv2.imwrite(str(a.cikti / "py" / f"{no}.png"), parca)   # JPEG'den önceki kırpıntı
        satirlar.append(satir)
        if i % 100 == 0:
            print(f"  {i}/{len(fotolar)}")
    sutunlar = ["no", "dosya", "dogru", "yol", "guven", "cx", "cy", "w", "h", "aci", "tambur_en", "tambur_boy",
                "sinir_x", "ters", "tur", "sol_en"]
    with open(a.cikti / "referans.csv", "w", newline="", encoding="utf-8") as f:
        y = csv.DictWriter(f, fieldnames=sutunlar, delimiter=";")
        y.writeheader()
        y.writerows(satirlar)
    print("yazıldı:", a.cikti / "referans.csv", len(satirlar))


if __name__ == "__main__":
    main()
