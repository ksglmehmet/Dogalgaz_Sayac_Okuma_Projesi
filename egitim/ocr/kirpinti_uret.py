#!/usr/bin/env python3
"""OCR ince ayarı, 1. adım: etiketli sayaç fotoğraflarından hattın ürettiği kırpıntıları (kırmızının solu) üretir.

Kırpıntılar, servisin ve telefonun OCR'a verdiğinin AYNISIDIR: YOLO → düz kesme → kırmızı sınır →
kırmızının solu → JPEG 95 (sunucu/sayac_okuma/hat.py). Model, sahada göreceği görüntüyle eğitilmiş olur.

Girdi: fotoğraf klasörleri; her birinde etiketler.csv (dosya;endeks). Birden çok klasör verilebilir.
  --sinav <klasör>: uçtan uca başarıyı ölçeceğiniz sınav seti. Kırpıntısı üretilir ama "sinav" diye
  işaretlenir; ince_ayar.py bunu ve AYNI ENDEKSİ taşıyan fotoğrafları eğitime almaz (aynı sayacın farklı
  kodlanmış kopyası eğitime girerse sınav sızar ve sonuç şişer).

Kullanım (depo kökünde, sunucu paketi kurulu: pip install -e "sunucu[yerel]"):
  python egitim/ocr/kirpinti_uret.py veri/etiketli_1 veri/etiketli_2 --sinav veri/saha_sinav --cikti veri/ocr_kirpinti

Çıktı: <cikti>/kirpintilar/<no>.jpg ve <cikti>/liste.csv (no;kaynak;dosya;endeks;sinav). Dosya adları kişisel
veri içerebileceği için kırpıntılar kısa numarayla adlandırılır; eşleşme liste.csv'dedir.
"""
import argparse                                 # komut satırı
import csv                                      # etiket ve liste dosyaları
import sys                                      # arama yolu
from pathlib import Path                        # dosya yolları

KOK = Path(__file__).resolve().parents[2]       # depo kökü
sys.path.insert(0, str(KOK / "sunucu"))


def etiketler(klasor):
    """klasor/etiketler.csv → [(dosya, endeks)]; boş / YOK / NULL endeksler atlanır."""
    with open(klasor / "etiketler.csv", encoding="utf-8-sig") as f:
        satirlar = list(csv.DictReader(f, delimiter=";"))
    return [(s["dosya"], s["endeks"].strip()) for s in satirlar
            if s.get("endeks", "").strip().isdigit()]   # yalnızca tam okunmuş (X'siz) etiketler


def main():
    ap = argparse.ArgumentParser(description="Etiketli fotoğraflardan OCR kırpıntıları üretir.")
    ap.add_argument("klasorler", nargs="+", type=Path, help="etiketli fotoğraf klasörleri (etiketler.csv ile)")
    ap.add_argument("--sinav", type=Path, help="sınav seti klasörü (eğitime girmez)")
    ap.add_argument("--yolo", default=str(KOK / "modeller" / "tambur_obb.pt"), help="YOLO modeli")
    ap.add_argument("--cikti", type=Path, required=True, help="çıktı klasörü")
    a = ap.parse_args()

    from sayac_okuma.hat import tambur_hazirla  # aynı hat
    from sayac_okuma.yolo import TamburBulucu
    bulucu = TamburBulucu(a.yolo)
    (a.cikti / "kirpintilar").mkdir(parents=True, exist_ok=True)
    isler = [(k, d, e, False) for k in a.klasorler for d, e in etiketler(k)]
    if a.sinav:
        isler += [(a.sinav, d, e, True) for d, e in etiketler(a.sinav)]
    satirlar, atlanan = [], {"tambur_yok": 0, "kirmizi_yok": 0, "dosya_yok": 0}
    for i, (klasor, dosya, endeks, sinav) in enumerate(isler, 1):
        yol = klasor / dosya
        if not yol.exists():
            atlanan["dosya_yok"] += 1
            continue
        bulgu = tambur_hazirla(yol.read_bytes(), bulucu)
        if "guven" not in bulgu:
            atlanan["tambur_yok"] += 1
            continue
        if "sol_jpeg" not in bulgu:
            atlanan["kirmizi_yok"] += 1
            continue
        no = f"k{i:06d}"
        (a.cikti / "kirpintilar" / f"{no}.jpg").write_bytes(bulgu["sol_jpeg"])   # OCR'ın göreceği JPEG 95
        satirlar.append({"no": no, "kaynak": klasor.name, "dosya": dosya, "endeks": endeks, "sinav": int(sinav)})
        if i % 200 == 0:
            print(f"  {i}/{len(isler)}")
    with open(a.cikti / "liste.csv", "w", newline="", encoding="utf-8") as f:
        y = csv.DictWriter(f, fieldnames=["no", "kaynak", "dosya", "endeks", "sinav"], delimiter=";")
        y.writeheader()
        y.writerows(satirlar)
    print(f"{len(satirlar)} kırpıntı yazıldı ({sum(s['sinav'] for s in satirlar)} sınav); atlanan: {atlanan}")


if __name__ == "__main__":
    main()
