#!/usr/bin/env python3
"""OCR ince ayarı, 3. adım: ONNX modelin çıktısını "yalnızca rakam"a indirger (model küçülmez, okuma değişmez).

PP-OCRv6 small her zaman adımında ~18 700 karakterin olasılığını verir. Telefonda bu dev tabloyu Dart
listesine çevirmek yavaştır ve sayaç tamburunda harf yoktur. Modelin sonuna bir "Gather" düğümü eklenir:
çıktı [1, adım, 11] olur (sınıf 0 = boş, 1..10 = '0'..'9'). Olasılıklar softmax'tan SONRA seçildiği için
okuma ve güven, bütün karakterlerle "yalnızca rakam" çözmeyle aynıdır.

Sunucu (OCR_MOTORU=onnx), komut satırı ve mobil paket bu biçimi bekler.

Kullanım:
  pip install onnx pyyaml
  python egitim/ocr/rakam_onnx.py veri/ocr_kirpinti/ince_ayar/PP-OCRv6_small_rec/cikarim --hedef modeller/rakam_ocr.onnx
  (klasörde inference.onnx ve inference.yml olmalı)
"""
import argparse                                 # komut satırı
from pathlib import Path                        # dosya yolları

import onnx                                     # ONNX model dosyasını okumak/yazmak
import yaml                                     # inference.yml'deki karakter listesi
from onnx import TensorProto, helper            # yeni düğüm ve sabit tensör


def main():
    ap = argparse.ArgumentParser(description="ONNX OCR modelinin çıktısını boş + 10 rakama indirger.")
    ap.add_argument("kaynak", type=Path, help="inference.onnx ve inference.yml'in olduğu klasör")
    ap.add_argument("--hedef", type=Path, default=Path("modeller/rakam_ocr.onnx"))
    a = ap.parse_args()

    ayar = yaml.safe_load(open(a.kaynak / "inference.yml", encoding="utf-8"))
    liste = [str(k) for k in ayar["PostProcess"]["character_dict"]] + [" "]   # PaddleOCR gibi sonuna boşluk
    siniflar = [0] + [liste.index(str(i)) + 1 for i in range(10)]           # boş (0) + '0'..'9' sınıf numaraları
    print("seçilen sınıflar:", siniflar)

    model = onnx.load(str(a.kaynak / "inference.onnx"))
    cikti = model.graph.output[0]               # tek çıktı: [1, adım, ~18 700]
    sabit = helper.make_tensor("rakam_siniflari", TensorProto.INT64, [len(siniflar)], siniflar)
    model.graph.initializer.append(sabit)
    model.graph.node.append(helper.make_node("Gather", [cikti.name, "rakam_siniflari"], ["rakam_olasilik"], axis=2))
    model.graph.output.remove(cikti)            # eski dev çıktıyı kaldır
    model.graph.output.append(helper.make_tensor_value_info("rakam_olasilik", TensorProto.FLOAT,
                                                            ["n", "adim", len(siniflar)]))
    onnx.checker.check_model(model)             # model geçerli mi
    a.hedef.parent.mkdir(parents=True, exist_ok=True)
    onnx.save(model, str(a.hedef))
    print("yazıldı:", a.hedef)


if __name__ == "__main__":
    main()
