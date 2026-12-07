#!/usr/bin/env python3
"""Eğitilmiş YOLO'yu mobil paket için LiteRT (TFLite, fp32) biçimine çevirir; yeniden eğitim yok.

İki model üretir (mobil paketin varsayılan adlarıyla):
  tambur_yolo.tflite        640 × 640 girdi (fotoğraf okuma)
  tambur_yolo_serit.tflite  640 en × 384 boy (canlı moddaki yatay şerit; gri dolgu yok, hesap ~%40 az)

YOLO tamamen evrişimli bir ağdır: ağırlıklar girdi boyuna bağlı değildir, 1024 ile eğitilen model 640'a
aynen aktarılır. Boyutlar 32'nin katı olmalı. Telefonda 640, 1024'ten belirgin hızlı ve saha setinde aynı
doğrulukta ölçüldü (docs/OLCUMLER.md). 8 bit nicemleme (w8a32/int8) denendi, telefonda LiteRT ile
çalışmadı; fp32 kullanılır.

Uyarı: Ultralytics'in LiteRT dönüşümü yalnızca Linux/macOS'ta çalışır. Windows'ta Docker kullanın:
  docker run --rm -v "$PWD:/is" -w /is ultralytics/ultralytics:latest-cpu \
      python egitim/yolo/disa_aktar.py modeller/tambur_obb.pt --cikti modeller

Kullanım:
  python egitim/yolo/disa_aktar.py runs/tambur_v1/weights/best.pt --cikti modeller
"""
import argparse                                 # komut satırı argümanları
import shutil                                   # dosya kopyalamak
import tempfile                                 # dönüşümün ara dosyaları için geçici klasör
from pathlib import Path                        # dosya yolları

HEDEFLER = [("tambur_yolo.tflite", 640, 640), ("tambur_yolo_serit.tflite", 640, 384)]   # (ad, en, boy)


def main():
    ap = argparse.ArgumentParser(description="YOLO'yu LiteRT fp32'ye çevirir (640 ve 640×384).")
    ap.add_argument("model", help="eğitilmiş .pt")
    ap.add_argument("--cikti", default="modeller", help="çıktı klasörü")
    a = ap.parse_args()
    from ultralytics import YOLO

    cikti = Path(a.cikti)
    cikti.mkdir(parents=True, exist_ok=True)
    for ad, en, boy in HEDEFLER:
        with tempfile.TemporaryDirectory() as gecici:   # ara dosyalar model klasörünü kirletmesin
            kopya = Path(gecici) / "model.pt"
            shutil.copy2(a.model, kopya)
            # imgsz=[boy, en]: ultralytics önce boyu, sonra eni ister; fp32 (nicemleme yok)
            f = YOLO(str(kopya)).export(format="litert", imgsz=[boy, en], device="cpu")
            shutil.copy2(f, cikti / ad)
        print(f"yazıldı: {cikti / ad} ({(cikti / ad).stat().st_size / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
