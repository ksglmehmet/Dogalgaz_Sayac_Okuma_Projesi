#!/usr/bin/env python3
"""Tambur bulucu YOLO OBB modelini eğitir (Ultralytics). Ayrıntı: egitim/yolo/README.md.

Veri klasörü (Ultralytics OBB biçimi):
  veri/tambur_obb/
  ├── images/train/  images/val/     fotoğraflar
  └── labels/train/  labels/val/     her fotoğrafa aynı adlı .txt:  0 x1 y1 x2 y2 x3 y3 x4 y4  (0–1)

Kullanım (NVIDIA GPU'lu makinede):
  python egitim/yolo/egit.py veri/tambur_obb --ad tambur_v1
  python egitim/yolo/egit.py veri/tambur_obb --ad deneme --tur 30 --batch 8      # küçük GPU / hızlı deneme
  python egitim/yolo/egit.py --surdur runs/tambur_v1/weights/last.pt             # yarım kalan eğitim

Çıktı: runs/<ad>/weights/best.pt (doğrulamada en iyi tur). Yayımlamadan önce: agirlik_temizle.py.
Varsayılanlar yayımlanan modelin (tambur_obb.pt) ayarlarıdır; gerekçeleri README § 5.
"""
import argparse                                 # komut satırı argümanları
from pathlib import Path                        # dosya yolları


def main():
    ap = argparse.ArgumentParser(description="Tambur bulucu YOLO OBB eğitimi.")
    ap.add_argument("veri", nargs="?", type=Path, help="veri klasörü (images/, labels/)")
    ap.add_argument("--ad", default="tambur", help="koşunun adı (runs/<ad>/)")
    ap.add_argument("--model", default="yolo11s-obb.pt",
                    help="başlangıç ağırlığı: genel yolo11s-obb.pt (sıfırdan) ya da kendi best.pt'niz (ince ayar)")
    ap.add_argument("--tur", type=int, default=150, help="en çok tur (epoch)")
    ap.add_argument("--sabir", type=int, default=40, help="doğrulama bu kadar tur iyileşmezse dur")
    ap.add_argument("--gorsel", type=int, default=1024, help="girdi boyu; tambur ince şerit olduğu için 1024")
    ap.add_argument("--batch", type=int, default=16, help="batch (L4'te 1024 px ile ~9,8 GB)")
    ap.add_argument("--cihaz", default="0", help='"0" ilk GPU, "cpu" işlemci (çok yavaş)')
    ap.add_argument("--surdur", help="yarım kalan eğitimin last.pt'si (diğer argümanlar yok sayılır)")
    a = ap.parse_args()

    from ultralytics import YOLO                # eğitim kütüphanesi (AGPL-3.0)
    if a.surdur:                                # kaldığı turdan, aynı argümanlarla
        YOLO(a.surdur).train(resume=True)
        return
    if a.veri is None:
        ap.error("veri klasörü gerekli")
    kok = a.veri.resolve()
    yaml = kok / "data.yaml"                    # Ultralytics veri seti tanımı
    yaml.write_text(f"path: {kok.as_posix()}\ntrain: images/train\nval: images/val\nnames:\n  0: tambur\n",
                    encoding="utf-8")
    YOLO(a.model).train(
        data=str(yaml), project="runs", name=a.ad, exist_ok=False,   # aynı adla ikinci koşu eskisini ezmesin
        device=a.cihaz, imgsz=a.gorsel, epochs=a.tur, patience=a.sabir, batch=a.batch,
        workers=8, cache="disk", seed=0,        # "ram" önbelleği sonuçları tekrarlanamaz yapabiliyor
        degrees=20.0,                           # eğik çekimler; OBB'de kutu görselle birlikte döner
        fliplr=0.0, flipud=0.0,                 # aynalanmış tamburda kırmızı haneler sola geçer: gerçekte yok
        mosaic=1.0, close_mosaic=10)            # son 10 tur mozaiksiz, gerçek tek fotoğraflarla


if __name__ == "__main__":
    main()
