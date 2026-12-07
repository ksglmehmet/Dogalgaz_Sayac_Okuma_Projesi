#!/usr/bin/env python3
"""Eğitilmiş modelleri GitHub Releases'ten indirir ve SHA-256 ile doğrular.

Modeller git deposunda değil, sürüm sayfasındadır (büyük ikili dosyalar). Bu betik yalnızca Python
standart kütüphanesini kullanır; kurulum gerektirmez.

Kullanım (depo kökünde):
  python modeller/indir.py                  # hepsi (~120 MB)
  python modeller/indir.py --sunucu         # yalnızca sunucu/komut satırı: tambur_obb.pt + rakam_ocr.onnx
  python modeller/indir.py --mobil          # yalnızca mobil: iki .tflite + rakam_ocr.onnx
  python modeller/indir.py --surum v1.0.0   # belirli bir sürümün modelleri

Dosyalar bu klasöre (modeller/) iner. Zaten inmiş ve sağlama toplamı doğru olan dosya yeniden indirilmez.
"""
import argparse                                 # komut satırı argümanları
import hashlib                                  # SHA-256 sağlama toplamı
import sys                                      # çıkış kodu
import urllib.request                           # indirme
from pathlib import Path                        # dosya yolları

DEPO = "ksglmehmet/Dogalgaz_Sayac_Okuma_Projesi"
VARSAYILAN_SURUM = "v1.0.0"
KLASOR = Path(__file__).resolve().parent        # modeller/
SUNUCU = ["tambur_obb.pt", "rakam_ocr.onnx"]
MOBIL = ["tambur_yolo.tflite", "tambur_yolo_serit.tflite", "rakam_ocr.onnx"]


def sha256(yol):
    """Dosyanın SHA-256 özeti (parça parça okunur, bellek dolmaz)."""
    h = hashlib.sha256()
    with open(yol, "rb") as f:
        for parca in iter(lambda: f.read(1 << 20), b""):
            h.update(parca)
    return h.hexdigest()


def beklenenler():
    """SHA256SUMS dosyasını okur: dosya adı → özet."""
    satirlar = (KLASOR / "SHA256SUMS").read_text(encoding="utf-8").splitlines()
    return {s.split()[1]: s.split()[0] for s in satirlar if s.strip()}


def main():
    ap = argparse.ArgumentParser(description="Modelleri GitHub Releases'ten indirir.")
    ap.add_argument("--surum", default=VARSAYILAN_SURUM, help=f"sürüm etiketi (varsayılan {VARSAYILAN_SURUM})")
    grup = ap.add_mutually_exclusive_group()
    grup.add_argument("--sunucu", action="store_true", help="yalnızca sunucu ve komut satırı modelleri")
    grup.add_argument("--mobil", action="store_true", help="yalnızca mobil modeller")
    a = ap.parse_args()

    ozet = beklenenler()
    dosyalar = SUNUCU if a.sunucu else MOBIL if a.mobil else list(ozet)
    hata = 0
    for ad in dosyalar:
        hedef = KLASOR / ad
        if hedef.exists() and sha256(hedef) == ozet[ad]:
            print(f"var     {ad}")
            continue
        url = f"https://github.com/{DEPO}/releases/download/{a.surum}/{ad}"
        print(f"iniyor  {ad} ← {url}")
        gecici = hedef.with_suffix(hedef.suffix + ".part")   # yarım kalan indirme asıl dosyanın yerini almasın
        try:
            urllib.request.urlretrieve(url, gecici)
        except Exception as e:                  # 404 (sürümde yok), ağ hatası
            print(f"  HATA: {e}")
            gecici.unlink(missing_ok=True)
            hata += 1
            continue
        if sha256(gecici) != ozet[ad]:          # bozuk ya da farklı sürümün dosyası
            print(f"  HATA: SHA-256 tutmuyor ({ad}); dosya silindi. --surum doğru mu?")
            gecici.unlink()
            hata += 1
            continue
        gecici.replace(hedef)
        print(f"  tamam ({hedef.stat().st_size / 1e6:.1f} MB)")
    sys.exit(1 if hata else 0)


if __name__ == "__main__":
    main()
