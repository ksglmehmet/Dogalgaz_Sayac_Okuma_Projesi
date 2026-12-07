#!/usr/bin/env python3
"""Doğruluk ölçümü: etiketli sayaç fotoğraflarını okur, sonucu doğru endeksle karşılaştırır.

Amaç "bu değişiklik okumayı iyileştirdi mi?" sorusunu sayıyla cevaplamak. Her koşu ayrı bir klasöre
yazılır; iki koşu --onceki ile karşılaştırılır.

İki çalışma biçimi:
  --yerel        Hattı bu süreçte çalıştırır (YOLO + ONNX OCR; sunucu gerekmez). Kurulum: pip install -e "sunucu[yerel]"
  --url <adres>  Fotoğrafları çalışan servise gönderir (anahtar SAYAC_API_KEY ortam değişkeninden).

Etiketler (doğru endeks), iki yoldan biri:
  1. Klasördeki etiketler.csv (ya da --etiketler): ";" ile ayrılmış, başlıkta dosya ve endeks sütunu.
     Sütun adları farklıysa --dosya-sutunu / --endeks-sutunu.
  2. --dosya-adindan: dosya adının başındaki rakamlar endekstir ("01234_....jpg", "01234-....jpg").
     Mobil örnek uygulamanın kayıtları bu biçimdedir.
  Endeks değerinde:  X = okunamayan hane (o hane puanlanmaz, ör. 0X234);  YOK / NULL / boş = sayaçta
  endeks görünmüyor ya da okunamıyor, doğru cevap null.

Ölçüler:
  tam doğru  : dönen endeks etiketin aynısı (bütün haneler)
  yanlış     : endeks döndü ama etiketten farklı (EN KÖTÜ durum: yanlış fatura)
  boş        : endeks dönmedi (uyarıyla); okuyucu elle girer
  güvenilirlik = tam doğru / (tam doğru + yanlış): dönen bir sayıya ne kadar güvenilir

Kullanım (depo kökünde):
  python araclar/degerlendir.py veri/saha_seti --yerel --etiket ilk
  python araclar/degerlendir.py veri/saha_seti --url http://localhost:30002/sayac-oku --etiket sunucu
  python araclar/degerlendir.py veri/saha_seti --yerel --etiket yeni --onceki degerlendirme/<koşu>/ozet.json

Çıktı (degerlendirme/<tarih-saat>_<etiket>/, git dışı; dosya adları ve endeksler içerir):
  sonuclar.csv  fotoğraf başına beklenen, okunan, sonuç, uyarı, OCR güveni, süre
  cevaplar.jsonl her fotoğrafın tam cevabı (adımlarıyla)
  ozet.json     sayısal özet (--onceki bunu okur)
  ozet.md       insan için rapor: oranlar, yanlış ve boş okunanların listesi
"""
import argparse                                 # komut satırı argümanları
import csv                                      # etiket ve sonuç dosyaları
import json                                     # özet ve cevaplar
import os                                       # ortam değişkeni (anahtar)
import re                                       # endeks ayıklama
import sys                                      # çıkış, arama yolu
import time                                     # tarih-saat damgası
import uuid                                     # multipart sınırı
import urllib.error                             # HTTP hataları
import urllib.request                           # servise istek (standart kütüphane)
from collections import Counter                 # uyarı sayımı
from pathlib import Path                        # dosya yolları

UZANTILAR = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}
BOS_ETIKETLER = {"", "YOK", "NULL", "NONE", "-"}  # "sayaçta endeks görünmüyor": doğru cevap null
KOK = Path(__file__).resolve().parents[1]       # depo kökü


def etiketleri_oku(klasor, a):
    """Dosya adı → beklenen endeks (None = endeks görünmüyor). Etiketsiz fotoğraf listeye girmez."""
    if a.dosya_adindan:                         # "01234_....jpg" → 01234
        etiket = {}
        for f in klasor.iterdir():
            m = re.match(r"^([0-9X]+)[_\-]", f.name)
            if f.suffix.lower() in UZANTILAR and m:
                etiket[f.name] = m.group(1)
        return etiket
    yol = Path(a.etiketler) if a.etiketler else klasor / "etiketler.csv"
    if not yol.exists():
        sys.exit(f"Etiket dosyası yok: {yol}  (--etiketler ya da --dosya-adindan kullanın)")
    with open(yol, encoding="utf-8-sig") as f:  # -sig: Excel'in eklediği BOM'u atar
        satirlar = list(csv.DictReader(f, delimiter=";"))
    etiket = {}
    for s in satirlar:
        deger = (s.get(a.endeks_sutunu) or "").strip().upper()
        etiket[s[a.dosya_sutunu].strip()] = None if deger in BOS_ETIKETLER else deger
    return etiket


def karsilastir(beklenen, okunan):
    """Sonuç: tam_dogru | yanlis | bos | dogru_bos (beklenen null, okunan null)."""
    if okunan is None:
        return "dogru_bos" if beklenen is None else "bos"
    if beklenen is None:
        return "yanlis"                         # endeks görünmüyordu ama sayı döndü
    desen = "^" + beklenen.replace("X", "[0-9]") + "$"   # X: okunamayan hane, her rakam olur
    return "tam_dogru" if re.match(desen, okunan) else "yanlis"


def servis_oku(url, anahtar, yol):
    """Fotoğrafı servise multipart olarak gönderir (standart kütüphaneyle). Döner: cevap sözlüğü."""
    sinir = uuid.uuid4().hex
    govde = (f"--{sinir}\r\nContent-Disposition: form-data; name=\"foto\"; filename=\"{yol.name}\"\r\n"
             f"Content-Type: application/octet-stream\r\n\r\n").encode() + yol.read_bytes() + f"\r\n--{sinir}--\r\n".encode()
    istek = urllib.request.Request(url, data=govde, method="POST", headers={
        "Content-Type": f"multipart/form-data; boundary={sinir}", "Authorization": f"Bearer {anahtar}"})
    try:
        with urllib.request.urlopen(istek, timeout=60) as c:
            return json.loads(c.read())
    except urllib.error.HTTPError as e:         # 503/504 vb.: cevap yok, nedeni uyarıya yaz
        return {"endeks": None, "uyari": f"http_{e.code}", "sure_sn": None, "adimlar": []}


def main():
    ap = argparse.ArgumentParser(description="Etiketli fotoğraflarla doğruluk ölçümü.")
    ap.add_argument("klasor", help="etiketli fotoğrafların klasörü")
    kip = ap.add_mutually_exclusive_group(required=True)
    kip.add_argument("--yerel", action="store_true", help="hattı bu süreçte çalıştır (sunucusuz)")
    kip.add_argument("--url", help="servis adresi, ör. http://localhost:30002/sayac-oku")
    ap.add_argument("--etiket", default="kosu", help="koşuya kısa ad (klasör adına eklenir)")
    ap.add_argument("--etiketler", help="etiket CSV'si (varsayılan: <klasor>/etiketler.csv)")
    ap.add_argument("--dosya-sutunu", default="dosya", help="CSV'de dosya adı sütunu")
    ap.add_argument("--endeks-sutunu", default="endeks", help="CSV'de doğru endeks sütunu")
    ap.add_argument("--dosya-adindan", action="store_true", help="endeksi dosya adının başından al")
    ap.add_argument("--yolo", default=str(KOK / "modeller" / "tambur_obb.pt"), help="--yerel: YOLO modeli")
    ap.add_argument("--ocr", default=str(KOK / "modeller" / "rakam_ocr.onnx"), help="--yerel: OCR modeli")
    ap.add_argument("--ocr-guven", type=float, default=0.85, help="--yerel: OCR güven eşiği (0 = kapalı)")
    ap.add_argument("--cikti", default=str(KOK / "degerlendirme"), help="sonuç klasörlerinin kökü")
    ap.add_argument("--onceki", help="önceki koşunun ozet.json'ı (farklar yazılır)")
    a = ap.parse_args()

    klasor = Path(a.klasor)
    etiket = etiketleri_oku(klasor, a)
    fotolar = [klasor / ad for ad in sorted(etiket) if (klasor / ad).exists()]
    if not fotolar:
        sys.exit("Etiketli fotoğraf bulunamadı.")
    print(f"{len(fotolar)} etiketli fotoğraf")

    if a.yerel:                                 # hattı bu süreçte kur
        sys.path.insert(0, str(KOK / "sunucu"))
        from sayac_okuma.hat import Okuyucu
        okuyucu = Okuyucu(a.yolo, a.ocr, en_az_ocr_guven=a.ocr_guven)
        oku = lambda yol: okuyucu.oku(yol.read_bytes())[0]   # noqa: E731
    else:
        anahtar = os.environ.get("SAYAC_API_KEY", "")
        if not anahtar:
            sys.exit("SAYAC_API_KEY ortam değişkeni boş.")
        oku = lambda yol: servis_oku(a.url, anahtar, yol)   # noqa: E731

    kosu = Path(a.cikti) / f"{time.strftime('%Y%m%d-%H%M%S')}_{a.etiket}"
    kosu.mkdir(parents=True, exist_ok=True)
    satirlar, cevaplar = [], open(kosu / "cevaplar.jsonl", "w", encoding="utf-8")
    for i, yol in enumerate(fotolar, 1):
        cevap = oku(yol)
        sonuc = karsilastir(etiket[yol.name], cevap.get("endeks"))
        ocr = next((s for s in cevap.get("adimlar", []) if s.get("ad") == "ocr"), {})
        satirlar.append({"dosya": yol.name, "beklenen": etiket[yol.name] or "", "okunan": cevap.get("endeks") or "",
                         "sonuc": sonuc, "uyari": cevap.get("uyari") or "", "ocr_ham": ocr.get("okunan", ""),
                         "ocr_guven": ocr.get("ocr_guven", ""), "sure_sn": cevap.get("sure_sn", "")})
        cevaplar.write(json.dumps({"dosya": yol.name, **cevap}, ensure_ascii=False) + "\n")
        if i % 25 == 0 or i == len(fotolar):
            print(f"  {i}/{len(fotolar)}")
    cevaplar.close()

    with open(kosu / "sonuclar.csv", "w", newline="", encoding="utf-8-sig") as f:   # -sig: Excel Türkçe karakterleri doğru açsın
        y = csv.DictWriter(f, fieldnames=list(satirlar[0]), delimiter=";")
        y.writeheader()
        y.writerows(satirlar)

    say = Counter(s["sonuc"] for s in satirlar)
    n = len(satirlar)
    dogru = say["tam_dogru"] + say["dogru_bos"]
    donen = say["tam_dogru"] + say["yanlis"]   # endeks dönen (ya da null beklenirken sayı dönen)
    sureler = sorted(float(s["sure_sn"]) for s in satirlar if s["sure_sn"] not in ("", None))
    ozet = {"etiket": a.etiket, "kip": "yerel" if a.yerel else a.url, "fotograf": n,
            "tam_dogru": say["tam_dogru"], "dogru_bos": say["dogru_bos"], "yanlis": say["yanlis"], "bos": say["bos"],
            "dogruluk": round(dogru / n, 4),
            "guvenilirlik": round(say["tam_dogru"] / donen, 4) if donen else None,
            "uyarilar": dict(Counter(s["uyari"] for s in satirlar if s["uyari"])),
            "sure_ortanca_sn": sureler[len(sureler) // 2] if sureler else None}
    (kosu / "ozet.json").write_text(json.dumps(ozet, ensure_ascii=False, indent=2), encoding="utf-8")

    md = [f"# Değerlendirme: {a.etiket}", "", f"- Fotoğraf: {n}",
          f"- Tam doğru: {say['tam_dogru']} (+ doğru boş {say['dogru_bos']}) → **doğruluk %{100 * ozet['dogruluk']:.1f}**",
          f"- Yanlış: {say['yanlis']} · Boş: {say['bos']}",
          f"- Güvenilirlik (dönen endekslerin doğru olanı): "
          + (f"%{100 * ozet['guvenilirlik']:.1f}" if ozet["guvenilirlik"] is not None else "-"),
          f"- Uyarılar: {ozet['uyarilar']}", f"- Süre (ortanca): {ozet['sure_ortanca_sn']} sn", ""]
    if a.onceki:                                # önceki koşuyla fark
        o = json.loads(Path(a.onceki).read_text(encoding="utf-8"))
        md += ["## Önceki koşuyla fark", ""] + [f"- {k}: {o.get(k)} → {ozet[k]}" for k in
                                                ("tam_dogru", "yanlis", "bos", "dogruluk", "guvenilirlik")] + [""]
    for baslik, tur in (("Yanlış okunanlar", "yanlis"), ("Boş dönenler", "bos")):
        liste = [s for s in satirlar if s["sonuc"] == tur]
        if liste:
            md += [f"## {baslik} ({len(liste)})", "", "| dosya | beklenen | okunan | uyarı | OCR ham |", "|---|---|---|---|---|"]
            md += [f"| {s['dosya']} | {s['beklenen']} | {s['okunan']} | {s['uyari']} | {s['ocr_ham']} |" for s in liste] + [""]
    (kosu / "ozet.md").write_text("\n".join(md), encoding="utf-8")
    print("\n".join(md[:8]))
    print(f"\nYazıldı: {kosu}")


if __name__ == "__main__":
    main()
