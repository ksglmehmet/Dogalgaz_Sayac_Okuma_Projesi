"""Eğitilmiş YOLO ağırlığını (.pt) yayımlamadan önce içindeki makineye özgü bilgileri temizler.

Neden: Ultralytics eğitim sonunda .pt dosyasının içine eğitim argümanlarını ve git bilgisini yazar.
Bunlarda eğitimin yapıldığı makinenin kullanıcı adı, klasör yolları (veri setinin yeri) ve deponun
son commit mesajı bulunur. Model paylaşılacaksa bunlar dışarı çıkmamalı.

Ne yapar:
  1. "git" bilgisini siler; eğitimden kalan optimizer/EMA durumunu atar (çıkarım için gerekmez, dosya küçülür).
  2. Eğitim argümanlarındaki (train_args ve modelin args'ı) yolları yalnızca dosya/klasör adına indirir:
     "/home/kullanici/proje/veri/data.yaml" → "data.yaml".
  3. Kaydettikten sonra dosyanın içini yeniden tarar; mutlak yol ya da verilen yasak sözcük kalmışsa
     dosyayı SİLER ve hata verir.

Kullanım:
  python egitim/yolo/agirlik_temizle.py runs/obb_v3/weights/best.pt modeller/tambur_obb.pt
  python egitim/yolo/agirlik_temizle.py best.pt temiz.pt --yasak sirketadi --yasak sunucuadi

Gerekenler: torch, ultralytics (modeli açmak için).
"""
import argparse                                 # komut satırı argümanları
import re                                       # yol ve yasak sözcük araması
import sys                                      # çıkış kodu
import zipfile                                  # torch.save çıktısı bir zip arşividir
from pathlib import PurePosixPath, PureWindowsPath   # yolun son parçasını almak için

# Mutlak yol gibi görünen metinler: /home/..., /root/..., /Users/..., C:\..., C:/...
# Sürücü harfinden önce harf olmamalı ("https://" yol sayılmasın), sonra ikinci bir eğik çizgi gelmemeli.
YOL_DESENI = re.compile(rb"(/home/|/root/|/Users/|/mnt/|/srv/|(?<![A-Za-z])[A-Za-z]:[\\/](?![\\/]))")


def ad(yol):
    """Yolun yalnızca son parçası (dosya ya da klasör adı)."""
    return PureWindowsPath(yol).name if "\\" in yol else PurePosixPath(yol).name


def yollari_kisalt(argumanlar):
    """Sözlük ya da nesne olarak verilen argümanlardaki yol değerlerini son parçalarına indirir."""
    sozluk = argumanlar if isinstance(argumanlar, dict) else getattr(argumanlar, "__dict__", {})
    for k, v in list(sozluk.items()):
        if isinstance(v, str) and ("/" in v or "\\" in v):   # yol gibi görünen her değer
            sozluk[k] = ad(v)


def tara(dosya, yasaklar):
    """Kaydedilen .pt'nin içindeki pickle'larda mutlak yol ya da yasak sözcük arar. Bulunanları döner."""
    bulunan = set()
    with zipfile.ZipFile(dosya) as z:
        for n in z.namelist():
            if not n.endswith(".pkl"):          # ağırlık tensörleri değil, yalnızca nesne kayıtları
                continue
            veri = z.read(n)
            for m in re.finditer(rb"[\x20-\x7e]{4,}", veri):   # okunabilir metin parçaları
                metin = m.group()
                if YOL_DESENI.search(metin) or any(y.lower().encode() in metin.lower() for y in yasaklar):
                    bulunan.add(metin.decode("ascii", "replace")[:120])
    return sorted(bulunan)


def main():
    ap = argparse.ArgumentParser(description="YOLO .pt dosyasından makineye özgü bilgileri temizler.")
    ap.add_argument("kaynak", help="eğitimden çıkan .pt (ör. runs/obb_v3/weights/best.pt)")
    ap.add_argument("hedef", help="temizlenmiş dosyanın yazılacağı yer")
    ap.add_argument("--yasak", action="append", default=[],
                    help="dosyada kalmaması gereken sözcük (ör. kullanıcı ya da şirket adı); birden çok verilebilir")
    a = ap.parse_args()

    import torch                                # .pt dosyasını açmak için
    ck = torch.load(a.kaynak, map_location="cpu", weights_only=False)   # ultralytics nesneleri de açılır
    if ck.get("model") is None and ck.get("ema") is not None:   # eğitim ortasındaki last.pt: model EMA'da
        ck["model"] = ck["ema"]                 # ultralytics de çıkarımda EMA ağırlığını kullanır
    if ck.get("model") is None:
        raise SystemExit("Dosyada model yok; beklenen ultralytics .pt biçimi değil.")
    ck.pop("git", None)                         # deponun kökü, dalı, son commit mesajı
    for k in ("optimizer", "ema", "updates", "scaler"):   # eğitime devam etmek için gereken durum
        ck[k] = None
    yollari_kisalt(ck.get("train_args", {}))    # eğitim argümanları
    model = ck.get("model")
    if model is not None and hasattr(model, "args"):
        yollari_kisalt(model.args)              # modelin kendi kopyası
    if model is not None and hasattr(model, "pt_path"):
        model.pt_path = ad(str(model.pt_path))
    torch.save(ck, a.hedef)

    kalan = tara(a.hedef, a.yasak)              # temizlik tam mı?
    if kalan:
        import os
        os.remove(a.hedef)                      # yarım temizlenmiş dosya ortada kalmasın
        print("Temizlenemeyen metinler kaldı, dosya yazılmadı:", *kalan, sep="\n  ")
        sys.exit(1)
    print(f"Temiz: {a.hedef}")


if __name__ == "__main__":
    main()
