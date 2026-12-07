#!/usr/bin/env python3
"""Çok sınıflı YOLO etiketlerinden yalnızca tambur (sınıf 0) satırlarını alır.

Yayımlanan model iki sınıflıdır (0 tambur, 1 barkod); barkod artık kullanılmıyor. Eski etiketlerle yeni,
tek sınıflı bir model eğitilecekse barkod satırları atılır. Kaynak klasöre dokunulmaz; alt klasör yapısı
(train/val) korunur.

Kullanım:  python egitim/yolo/tek_sinif.py eski_veri/labels yeni_veri/labels
"""
import sys
from pathlib import Path

if len(sys.argv) != 3:
    sys.exit(__doc__)
kaynak, hedef = Path(sys.argv[1]), Path(sys.argv[2])
sayi = 0
for f in kaynak.rglob("*.txt"):
    satirlar = [x for x in f.read_text(encoding="utf-8").splitlines() if x.split()[:1] == ["0"]]   # yalnızca tambur
    yeni = hedef / f.relative_to(kaynak)        # train/val alt klasörü korunur
    yeni.parent.mkdir(parents=True, exist_ok=True)
    yeni.write_text("\n".join(satirlar) + ("\n" if satirlar else ""), encoding="utf-8")
    sayi += 1
print(f"{sayi} etiket dosyası yazıldı: {hedef}")
