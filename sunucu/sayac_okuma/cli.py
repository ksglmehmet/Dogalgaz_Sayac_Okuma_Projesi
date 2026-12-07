"""Komut satırından sayaç okuma (sunucusuz): bir ya da birkaç fotoğraf → endeks.

Kurulum (sunucu/ klasöründe):  pip install -e ".[yerel]"
Modeller:                      python ../modeller/indir.py   (modeller/README.md)

Örnekler:
  sayac-oku sayac.jpg
  sayac-oku fotolar/*.jpg --json sonuc.jsonl
  sayac-oku sayac.jpg --kaydet inceleme/      # tambur ve OCR'a giden kırpıntı PNG olarak yazılır
  sayac-oku sayac.jpg --ayrinti               # adım adım ne yapıldığı (servisin "adimlar" alanı)

Çıktı her fotoğraf için bir satır: dosya, endeks (ya da "-" ve neden), OCR güveni, süre.
"""
import argparse                                 # komut satırı argümanları
import glob                                     # Windows'ta "*.jpg" kabuk tarafından açılmaz; burada açılır
import json                                     # --json ve --ayrinti çıktısı
import sys                                      # çıkış kodu
from pathlib import Path                        # dosya yolları

def model_klasoru():
    """Modellerin klasörü: SAYAC_MODEL_KLASORU, yoksa deponun modeller/ klasörü, yoksa ./modeller."""
    import os
    adaylar = [os.environ.get("SAYAC_MODEL_KLASORU"),
               Path(__file__).resolve().parents[2] / "modeller",   # depodan kurulduysa (pip install -e)
               Path.cwd() / "modeller"]
    for a in adaylar:
        if a and (Path(a) / "tambur_obb.pt").exists():
            return Path(a)
    return Path.cwd() / "modeller"


VARSAYILAN_YOLO = model_klasoru() / "tambur_obb.pt"
VARSAYILAN_OCR = model_klasoru() / "rakam_ocr.onnx"


def dosyalari_topla(desenler):
    """Verilen yolları ve desenleri (klasör, *.jpg) fotoğraf listesine çevirir."""
    uzantilar = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}
    dosyalar = []
    for d in desenler:
        p = Path(d)
        if p.is_dir():                          # klasör verildiyse içindeki fotoğraflar
            dosyalar += sorted(f for f in p.iterdir() if f.suffix.lower() in uzantilar)
        else:                                   # dosya ya da joker desen
            dosyalar += sorted(Path(x) for x in glob.glob(d)) or [p]
    return dosyalar


def main(argv=None):
    ap = argparse.ArgumentParser(prog="sayac-oku", description="Sayaç fotoğrafından endeksi okur (sunucusuz).")
    ap.add_argument("fotolar", nargs="+", help="fotoğraf dosyaları, klasör ya da desen (ör. fotolar/*.jpg)")
    ap.add_argument("--yolo", default=str(VARSAYILAN_YOLO), help="YOLO OBB modeli (.pt)")
    ap.add_argument("--ocr", default=str(VARSAYILAN_OCR), help="rakam OCR modeli (.onnx, boş + 10 rakam)")
    ap.add_argument("--cihaz", default="cpu", help='YOLO cihazı: "cpu" ya da GPU numarası ("0")')
    ap.add_argument("--gorsel", type=int, default=1024, help="YOLO girdi boyu (model 1024 ile eğitildi)")
    ap.add_argument("--guven", type=float, default=0.50, help="tambur sayılacak en az YOLO güveni")
    ap.add_argument("--ocr-guven", type=float, default=0.85,
                    help="OCR güveni bunun altındaysa endeks dönmez (varsayılan 0.85; 0 = kapalı; docs/OLCUMLER.md)")
    ap.add_argument("--json", help="her fotoğrafın tam cevabını bu .jsonl dosyasına yaz")
    ap.add_argument("--kaydet", help="tambur ve kırpıntı görüntülerini bu klasöre yaz (inceleme için)")
    ap.add_argument("--ayrinti", action="store_true", help="adımları ekrana yaz")
    a = ap.parse_args(argv)

    for ad, yol in (("YOLO", a.yolo), ("OCR", a.ocr)):
        if not Path(yol).exists():              # model yoksa yol göster
            sys.exit(f"{ad} modeli bulunamadı: {yol}\nİndirmek için: python modeller/indir.py (modeller/README.md)")

    import cv2                                  # yalnızca --kaydet için
    from .hat import Okuyucu
    okuyucu = Okuyucu(a.yolo, a.ocr, yolo_gorsel=a.gorsel, yolo_cihaz=a.cihaz, en_az_guven=a.guven,
                      en_az_ocr_guven=a.ocr_guven)
    dosyalar = dosyalari_topla(a.fotolar)
    jsonl = open(a.json, "w", encoding="utf-8") if a.json else None
    kayit = Path(a.kaydet) if a.kaydet else None
    if kayit:
        kayit.mkdir(parents=True, exist_ok=True)

    okunan = 0
    for yol in dosyalar:
        try:
            cevap, bulgu = okuyucu.oku(yol.read_bytes(), teshis=True)
        except Exception as e:                  # açılamayan dosya vb.: diğerlerine devam
            print(f"{yol.name}\tHATA: {e}")
            continue
        okunan += cevap["endeks"] is not None
        ocr = next((s for s in cevap["adimlar"] if s["ad"] == "ocr"), {})
        guven = f"{ocr['ocr_guven']:.2f}" if "ocr_guven" in ocr else "-"
        print(f"{yol.name}\t{cevap['endeks'] or '-'}\t{cevap['uyari'] or ''}\tocr_guven={guven}\t{cevap['sure_sn']} sn")
        if a.ayrinti:
            for s in cevap["adimlar"]:
                print(f"    {s['adim']}. {s['ad']}: {s['aciklama']}")
        if jsonl:
            jsonl.write(json.dumps({"dosya": str(yol), **cevap}, ensure_ascii=False) + "\n")
        if kayit and "kesit" in bulgu:          # tambur bulunduysa görüntüleri yaz
            cv2.imwrite(str(kayit / f"{yol.stem}_tambur.png"), bulgu["kesit"])
            if "sol" in bulgu:
                cv2.imwrite(str(kayit / f"{yol.stem}_ocr.png"), bulgu["sol"])
    if jsonl:
        jsonl.close()
    print(f"\n{okunan}/{len(dosyalar)} fotoğrafta endeks okundu.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
