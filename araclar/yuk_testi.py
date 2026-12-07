#!/usr/bin/env python3
"""Yük testi: servise aynı anda çok sayıda istek atar; durum kodlarını, süreleri ve tutarlılığı özetler.

Amaç "200 okuyucu aynı anda fotoğraf gönderirse ne olur?" sorusunu ölçerek cevaplamak ve kabul kontrolü
ayarını (ESZAMANLI_MODEL_ISTEGI) donanıma göre seçmek. Yalnızca Python standart kütüphanesi kullanır.

Kullanım:
  export SAYAC_API_KEY=<anahtar>
  python araclar/yuk_testi.py --eszamanli 200 --toplam 1000 veri/ornekler/*.jpg

  --eszamanli : aynı anda açık tutulan istek (eşzamanlı kullanıcı)
  --toplam    : gönderilecek toplam istek; fotoğraflar sırayla dönüşümlü kullanılır
  --url       : varsayılan http://127.0.0.1:30002/sayac-oku

Tutarlılık: aynı fotoğraf her seferinde aynı endeksi almalı; farklı cevaplar "tutarsız" sayılır.
Not: yüzlerce iş parçacığı tek Python sürecinde çalıştığı için istemcinin ölçtüğü süre biraz şişer;
cevaptaki sure_sn servisin kendi ölçümüdür. Kesin hız ölçümü için curl/hey/k6 gibi bir araç kullanın.
"""
import argparse
import json
import os
import statistics
import sys
import time
import urllib.error
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor


def tek_istek(url, anahtar, ad, veri):
    """Bir istek gönderir; durum kodu, süre ve cevabı döner. Hata olsa da döner, çökmez."""
    sinir = uuid.uuid4().hex
    govde = (f"--{sinir}\r\nContent-Disposition: form-data; name=\"foto\"; filename=\"{ad}\"\r\n"
             "Content-Type: application/octet-stream\r\n\r\n").encode() + veri + f"\r\n--{sinir}--\r\n".encode()
    istek = urllib.request.Request(url, data=govde, method="POST", headers={
        "Content-Type": f"multipart/form-data; boundary={sinir}", "Authorization": f"Bearer {anahtar}"})
    t = time.time()
    try:
        with urllib.request.urlopen(istek, timeout=300) as r:
            return {"ad": ad, "kod": r.status, "sure": time.time() - t, "cevap": json.load(r)}
    except urllib.error.HTTPError as e:
        return {"ad": ad, "kod": e.code, "sure": time.time() - t, "cevap": None}
    except Exception as e:                      # bağlantı reddi, zaman aşımı vb.
        return {"ad": ad, "kod": type(e).__name__, "sure": time.time() - t, "cevap": None}


def yuzdelik(degerler, p):
    s = sorted(degerler)
    return s[min(len(s) - 1, int(len(s) * p))]


def ozet(baslik, d):
    if d:
        print(f"{baslik}: ort {statistics.mean(d):.2f} | p50 {yuzdelik(d, .5):.2f} | "
              f"p95 {yuzdelik(d, .95):.2f} | en uzun {max(d):.2f}")


def main():
    ap = argparse.ArgumentParser(description="Sayaç okuma servisine yük testi.")
    ap.add_argument("--url", default="http://127.0.0.1:30002/sayac-oku")
    ap.add_argument("--eszamanli", type=int, default=50)
    ap.add_argument("--toplam", type=int, default=200)
    ap.add_argument("fotolar", nargs="+")
    a = ap.parse_args()
    anahtar = os.environ.get("SAYAC_API_KEY", "")
    if not anahtar:
        sys.exit("SAYAC_API_KEY ortam değişkeni boş (anahtarı komut satırına yazmayın; geçmişe kaydedilir).")

    fotolar = [(os.path.basename(f), open(f, "rb").read()) for f in a.fotolar]
    isler = [fotolar[i % len(fotolar)] for i in range(a.toplam)]
    print(f"{a.toplam} istek, aynı anda {a.eszamanli}, {len(fotolar)} farklı fotoğraf → {a.url}")
    t0 = time.time()
    with ThreadPoolExecutor(max_workers=a.eszamanli) as havuz:
        sonuclar = list(havuz.map(lambda x: tek_istek(a.url, anahtar, *x), isler))
    gecen = time.time() - t0

    kodlar = {}
    for s in sonuclar:
        kodlar[s["kod"]] = kodlar.get(s["kod"], 0) + 1
    basarili = [s for s in sonuclar if s["kod"] == 200]
    dagilim = {}                                # fotoğraf → {endeks: kaç kez}
    for s in basarili:
        d = dagilim.setdefault(s["ad"], {})
        e = s["cevap"]["endeks"]
        d[e] = d.get(e, 0) + 1
    tutarsiz = sum(sum(d.values()) - max(d.values()) for d in dagilim.values())

    print(f"Toplam süre      : {gecen:.1f} sn")
    print(f"Saniyede cevap   : {len(basarili) / gecen:.1f}")
    print(f"Durum kodları    : {kodlar}   (503 = meşgul, 504 = süre sınırı; istemci tekrar dener)")
    ozet("İstek süresi (sn)", [s["sure"] for s in basarili])
    ozet("Servis süresi(sn)", [s["cevap"]["sure_sn"] for s in basarili])
    for kod in (503, 504):
        ozet(f"{kod} süresi (sn) ", [s["sure"] for s in sonuclar if s["kod"] == kod])
    print(f"Tutarsız cevap   : {tutarsiz}")


if __name__ == "__main__":
    main()
