#!/usr/bin/env python3
"""OCR ince ayarı, 2. adım: PaddleOCR PP-OCRv6 small tanıma modelini kendi kırpıntılarımızla ince ayarlamak.

Adımlar (--adim veri|egit|cevir|olc|hepsi; her biri ayrı çağrılabilir):
  veri : egitim.txt / dogrulama.txt yazar (PaddleOCR biçimi: yol<TAB>etiket). Sınav setindeki kırpıntılar
         ve sınav setiyle AYNI ENDEKSİ taşıyanlar eğitime girmez (sızıntı olmasın). Eğitim/doğrulama ayrımı
         endekse göre yapılır (aynı sayacın kopyaları aynı tarafa düşer); %10 doğrulama, sabit tohum.
  egit : PaddleOCR'ın tools/train.py'si, resmi önceden eğitilmiş ağırlıktan başlayarak.
  cevir: tools/export_model.py (Paddle çıkarım biçimi) → paddle2onnx (ONNX). Sonra rakam_onnx.py.
  olc  : sınav setinde hazır ve ince ayarlı modelin tam doğru oranı (yalnızca rakam çözme).

Gerekenler: PaddleOCR deposunun klonu (--paddleocr) ve paddlepaddle (GPU için paddlepaddle-gpu),
paddle2onnx, onnxruntime, pyyaml. Ayrıntı ve sürümler: egitim/ocr/README.md.

Kullanım:
  python egitim/ocr/ince_ayar.py --veri veri/ocr_kirpinti --paddleocr ~/PaddleOCR --adim hepsi --gpu --tur 50
Çıktı: <veri>/ince_ayar/<model>/ (model/, cikarim/inference.onnx, olcum.csv)
"""
import argparse                                 # komut satırı
import csv                                      # liste ve sonuç dosyaları
import random                                   # doğrulama ayırmak (sabit tohum)
import subprocess                               # PaddleOCR komutları
import sys                                      # Python yolu
import urllib.request                           # önceden eğitilmiş ağırlığı indirmek
from pathlib import Path                        # dosya yolları

AGIRLIK = "https://paddle-model-ecology.bj.bcebos.com/paddlex/official_pretrained_model"   # resmi eğitim ağırlıkları
HAZIR = "https://paddle-model-ecology.bj.bcebos.com/paddlex/official_inference_model/paddle3.0.0"   # resmi çıkarım modelleri
BATCH = 32                                      # bir adımda kaç kırpıntı


def liste_oku(veri):
    with open(veri / "liste.csv", encoding="utf-8") as f:
        return list(csv.DictReader(f, delimiter=";"))


def veri_yaz(veri, klasor):
    """egitim.txt ve dogrulama.txt (yol kirpintilar/ klasörüne göre)."""
    liste = liste_oku(veri)
    sinav_endeks = {s["endeks"] for s in liste if s["sinav"] == "1"}
    adaylar = [s for s in liste if s["sinav"] != "1" and s["endeks"] not in sinav_endeks]
    atlanan = sum(1 for s in liste if s["sinav"] != "1" and s["endeks"] in sinav_endeks)
    endeksler = sorted({s["endeks"] for s in adaylar})
    random.Random(0).shuffle(endeksler)         # sabit tohum: her koşuda aynı ayrım
    dogrulama = set(endeksler[:max(1, len(endeksler) // 10)])
    klasor.mkdir(parents=True, exist_ok=True)
    for ad, secim in (("egitim", lambda s: s["endeks"] not in dogrulama), ("dogrulama", lambda s: s["endeks"] in dogrulama)):
        with open(klasor / f"{ad}.txt", "w", encoding="utf-8") as f:
            for s in filter(secim, adaylar):
                f.write(f"{s['no']}.jpg\t{s['endeks']}\n")
    print(f"veri: {len(adaylar)} kırpıntı ({len(dogrulama)} endeks doğrulamada); "
          f"sınavla aynı endeksi taşıdığı için atlanan {atlanan}")


def yml(depo, model):
    surum = "PP-OCRv6" if "v6" in model else "PP-OCRv5"
    return depo / "configs" / "rec" / surum / f"{model}.yml"


def ayarlar(a, klasor, tur, adim_per_tur=1):
    """PaddleOCR eğitim ayarına kendi verimiz için yapılan değişiklikler (-o ile verilir)."""
    sozluk = "ppocrv6_dict.txt" if "v6" in a.model else "ppocrv5_dict.txt"
    kirp = (a.veri / "kirpintilar").resolve()
    return [
        f"Global.use_gpu={a.gpu}", "Global.distributed=False", f"Global.epoch_num={tur}",
        f"Global.pretrained_model={klasor}/onceden/{a.model}_pretrained",
        f"Global.character_dict_path={a.paddleocr}/ppocr/utils/dict/{sozluk}",
        f"Global.save_model_dir={klasor}/model", "Global.save_epoch_step=1000", "Global.print_batch_step=10",
        f"Global.eval_batch_step=[0,{adim_per_tur}]",                        # her tur sonunda doğrulama
        "Optimizer.lr.learning_rate=0.0002", "Optimizer.lr.warmup_epoch=2",   # ince ayar: düşük öğrenme hızı
        f"Train.dataset.data_dir={kirp}", f"Train.dataset.label_file_list=['{klasor}/egitim.txt']",
        f"Train.sampler.first_bs={BATCH}", f"Train.loader.batch_size_per_card={BATCH}", "Train.loader.num_workers=4",
        f"Eval.dataset.data_dir={kirp}", f"Eval.dataset.label_file_list=['{klasor}/dogrulama.txt']",
        "Eval.loader.batch_size_per_card=64", "Eval.loader.num_workers=2",
    ]


def egit(a, klasor):
    (klasor / "onceden").mkdir(parents=True, exist_ok=True)
    hedef = klasor / "onceden" / f"{a.model}_pretrained.pdparams"
    if not hedef.exists():
        urllib.request.urlretrieve(f"{AGIRLIK}/{a.model}_pretrained.pdparams", hedef)
    adim = max(1, sum(1 for _ in open(klasor / "egitim.txt", encoding="utf-8")) // BATCH)
    subprocess.run([sys.executable, str(a.paddleocr / "tools" / "train.py"), "-c", str(yml(a.paddleocr, a.model)),
                    "-o", *ayarlar(a, klasor, a.tur, adim)], check=True, cwd=str(klasor))


def cevir(a, klasor):
    cikarim = klasor / "cikarim"
    subprocess.run([sys.executable, str(a.paddleocr / "tools" / "export_model.py"), "-c", str(yml(a.paddleocr, a.model)),
                    "-o", *ayarlar(a, klasor, 1), f"Global.pretrained_model={klasor}/model/best_accuracy",
                    f"Global.save_inference_dir={cikarim}"], check=True, cwd=str(klasor))
    subprocess.run(["paddle2onnx", "--model_dir", str(cikarim), "--model_filename", "inference.json",
                    "--params_filename", "inference.pdiparams", "--save_file", str(cikarim / "inference.onnx")],
                   check=True)
    print("ONNX:", cikarim / "inference.onnx", "→ sonra: python egitim/ocr/rakam_onnx.py", cikarim)


def olc(a, klasor):
    """Sınav setinde hazır ve ince ayarlı model (yalnızca rakam çözme, telefondaki ön işlemeyle)."""
    import io, tarfile                          # noqa: E401  hazır modeli indirmek için
    import cv2
    import numpy as np
    import onnxruntime as ort
    import yaml
    kok = Path(__file__).resolve().parents[2]
    sys.path.insert(0, str(kok / "sunucu"))
    from sayac_okuma.ocr import on_isle
    sinav = [s for s in liste_oku(a.veri) if s["sinav"] == "1"]
    if not sinav:
        print("sınav seti yok (kirpinti_uret.py --sinav)")
        return
    hazir = klasor / "hazir"
    if not (hazir / "inference.onnx").exists():   # karşılaştırma için resmi hazır model
        hazir.mkdir(parents=True, exist_ok=True)
        veri = urllib.request.urlopen(f"{HAZIR}/{a.model}_onnx_infer.tar", timeout=300).read()
        with tarfile.open(fileobj=io.BytesIO(veri)) as t:
            for u in t.getmembers():
                if Path(u.name).name in ("inference.onnx", "inference.yml"):
                    (hazir / Path(u.name).name).write_bytes(t.extractfile(u).read())
    satirlar = []
    for etiket, yer in (("hazır", hazir), ("ince ayarlı", klasor / "cikarim")):
        karakter = [str(k) for k in yaml.safe_load(open(yer / "inference.yml", encoding="utf-8"))["PostProcess"]["character_dict"]]
        rakam = [0] + [karakter.index(str(r)) + 1 for r in range(10)]   # boş + '0'..'9' sınıfları
        oturum = ort.InferenceSession(str(yer / "inference.onnx"), providers=["CPUExecutionProvider"])
        girdi = oturum.get_inputs()[0].name
        dogru = 0
        for s in sinav:
            o = oturum.run(None, {girdi: on_isle(cv2.imread(str(a.veri / "kirpintilar" / f"{s['no']}.jpg")))})[0][0]
            secim = np.asarray(rakam)[o[:, rakam].argmax(axis=1)]   # her adımda yalnızca boş ve rakamlar
            metin, onceki = [], -1
            for c in secim:
                if c != 0 and c != onceki:
                    metin.append(karakter[c - 1])
                onceki = c
            dogru += "".join(metin) == s["endeks"]
        satirlar.append({"agirlik": etiket, "tam_dogru": dogru, "n": len(sinav), "oran": round(dogru / len(sinav), 4)})
        print(satirlar[-1])
    with open(klasor / "olcum.csv", "w", newline="", encoding="utf-8") as f:
        y = csv.DictWriter(f, fieldnames=list(satirlar[0]), delimiter=";")
        y.writeheader()
        y.writerows(satirlar)


def main():
    ap = argparse.ArgumentParser(description="PP-OCRv6 small ince ayarı (PaddleOCR).")
    ap.add_argument("--veri", type=Path, required=True, help="kirpinti_uret.py'nin çıktı klasörü")
    ap.add_argument("--paddleocr", type=Path, help="PaddleOCR deposunun klonu (egit, cevir için)")
    ap.add_argument("--model", default="PP-OCRv6_small_rec")
    ap.add_argument("--adim", default="hepsi", choices=["veri", "egit", "cevir", "olc", "hepsi"])
    ap.add_argument("--tur", type=int, default=50, help="eğitim tur sayısı (yayımlanan model: 50)")
    ap.add_argument("--gpu", action="store_true", help="NVIDIA GPU ile eğit")
    a = ap.parse_args()
    a.veri = a.veri.resolve()
    klasor = a.veri / "ince_ayar" / a.model
    if a.adim in ("egit", "cevir", "hepsi") and not a.paddleocr:
        ap.error("--paddleocr gerekli")
    if a.paddleocr:
        a.paddleocr = a.paddleocr.resolve()
    if a.adim in ("veri", "hepsi"):
        veri_yaz(a.veri, klasor)
    if a.adim in ("egit", "hepsi"):
        egit(a, klasor)
    if a.adim in ("cevir", "hepsi"):
        cevir(a, klasor)
    if a.adim in ("olc", "hepsi"):
        olc(a, klasor)


if __name__ == "__main__":
    main()
