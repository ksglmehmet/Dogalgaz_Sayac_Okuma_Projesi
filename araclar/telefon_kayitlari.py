r"""Telefondan gelen okuma kayıtlarını (zip) bilgisayardaki veri klasörüne açar ve etiket tablosu üretir.

Örnek uygulamada (mobil/ornek_uygulama) canlı okuma "Doğru" / "Yanlış" diye işaretlenince en iyi kare, OCR'a
giden parça ve bilgiler telefonda Download/SayacOkuma/'ya yazılır. Ana ekrandaki "Paylaş (zip)" hepsini tek zip
yapar. Zip'i bilgisayara alın (e-posta, bulut, mesajlaşma uygulamasında "belge" olarak; "galeri" olarak gönderilen
fotoğraflar küçültülür), sonra depo kökünde:

  python araclar/telefon_kayitlari.py SayacOkuma_20260101-101512.zip

Birden çok zip verilebilir. Her zip bütün kayıtları içerir (telefon her seferinde hepsini paketler); daha önce
alınmış dosyalar atlanır, yalnızca yeniler kopyalanır.

Çıktı (varsayılan veri/telefon_kayitlari/, git dışı):
  <doğru endeks>_<tarih-saat>_<dogru|yanlis>.jpg        en iyi kare (bütün dik kare)
  <...>_ocr.png                                        OCR'a giden parça
  <...>.json                                           okuma bilgileri (tambur köşeleri dahil)
  etiketler.csv                                        her kayıt bir satır; araclar/degerlendir.py bunu okur

Yalnızca Python'un kendi kütüphaneleri kullanılır; fotoğraflar açılmaz, yalnızca kopyalanır.
"""
import argparse                                 # komut satırı argümanları
import csv                                      # etiketler.csv'yi yazmak için
import json                                     # kayıtların bilgi dosyaları
import zipfile                                  # telefondan gelen zip
from pathlib import Path                        # dosya yolları

KOK = Path(__file__).resolve().parents[1]       # depo kökü (araclar/ → bir üst)
HEDEF = KOK / "veri" / "telefon_kayitlari"      # varsayılan çıktı klasörü (git dışı)
UZANTILAR = {".jpg", ".png", ".json"}           # zip'ten alınacak dosya türleri
SUTUNLAR = [                                    # etiketler.csv sütunları (sırasıyla)
    "dosya",                                    # fotoğrafın adı (degerlendir.py bu sütunu okur)
    "endeks",                                   # doğru endeks (kullanıcının doğruladığı ya da yazdığı)
    "sonuc",                                    # dogru / yanlis (uygulamanın gösterdiği sonuç)
    "gosterilen_endeks",                        # uygulamanın ekranda gösterdiği endeks
    "kare_endeksi",                             # kaydedilen karenin kendi okunuşu
    "kesinlesti",                               # 5 okumanın 3'ü aynı mıydı
    "ocr_guven",                                # OCR güveni (0–1)
    "tambur_guven",                             # YOLO tambur güveni (0–1)
    "tambur_var",                               # tambur köşeleri kayıtlı mı (YOLO etiket taslağı)
    "kare_hizi",                                # kamera kare hızı (istenen)
    "fener",                                    # fener açık mıydı
    "netlik_orani",                             # karenin göreli netliği
    "cihaz",                                    # telefonun modeli
    "zaman",                                    # kayıt zamanı (telefonun saati)
    "etiket_kaynagi",                           # etiketin nereden geldiği
]


def zipi_ac(zip_yolu: Path, hedef: Path) -> tuple[int, int]:
    """Zip'teki kayıt dosyalarını hedefe kopyalar. Döner: (yeni, atlanan) dosya sayısı."""
    yeni = atlanan = 0                          # sayaçlar
    with zipfile.ZipFile(zip_yolu) as z:        # zip'i aç
        for uye in z.infolist():                # zip içindeki her dosya
            if uye.is_dir():                    # klasör girdisi: atla
                continue
            ad = Path(uye.filename).name        # yalnızca dosya adı (zip içindeki klasör yolu atılır; güvenlik)
            if Path(ad).suffix.lower() not in UZANTILAR or ad.startswith("."):   # beklenmeyen dosya: atla
                continue
            yer = hedef / ad                    # kopyalanacağı yer
            if yer.exists():                    # daha önce alınmış (adında saniyeli zaman var, aynı ad = aynı kayıt)
                atlanan += 1                    # say ve geç
                continue
            yer.write_bytes(z.read(uye))        # dosyayı kopyala
            yeni += 1                           # say
    return yeni, atlanan                        # sonuç


def tabloyu_yaz(hedef: Path) -> tuple[int, int]:
    """Hedefteki bütün JSON'lardan etiketler.csv üretir. Döner: (doğru, yanlış) kayıt sayısı."""
    satirlar = []                               # tablo satırları
    for j in sorted(hedef.glob("*.json")):      # her kaydın bilgi dosyası (ada göre sıralı)
        b = json.loads(j.read_text(encoding="utf-8"))   # bilgileri oku
        satirlar.append({                       # tablo satırı
            "dosya": b.get("foto"),
            "endeks": b.get("dogru_endeks"),
            "sonuc": b.get("sonuc"),
            "gosterilen_endeks": b.get("gosterilen_endeks") or "",
            "kare_endeksi": b.get("kare_endeksi") or "",
            "kesinlesti": b.get("kesinlesti"),
            "ocr_guven": round(b.get("ocr_guven") or 0, 4),
            "tambur_guven": round(b.get("tambur_guven") or 0, 4),
            "tambur_var": b.get("tambur_koseleri") is not None,
            "kare_hizi": b.get("kare_hizi"),
            "fener": b.get("fener"),
            "netlik_orani": b.get("netlik_orani"),
            "cihaz": b.get("cihaz"),
            "zaman": b.get("zaman"),
            "etiket_kaynagi": "telefon, kullanıcı doğruladı" if b.get("sonuc") == "dogru"
                              else "telefon, kullanıcı düzeltti",   # elle doğrulanmış etiket
        })
    with open(hedef / "etiketler.csv", "w", newline="", encoding="utf-8-sig") as f:   # Excel Türkçe karakteri doğru açsın
        yazici = csv.DictWriter(f, fieldnames=SUTUNLAR, delimiter=";")   # ; ayraç (Türkçe Excel)
        yazici.writeheader()                    # başlık satırı
        yazici.writerows(satirlar)              # kayıtlar
    dogru = sum(1 for s in satirlar if s["sonuc"] == "dogru")   # doğru okunanlar
    return dogru, len(satirlar) - dogru         # (doğru, yanlış)


def main() -> None:
    ap = argparse.ArgumentParser(description="Telefondaki okuma kayıtlarını (zip) veri klasörüne açar.")
    ap.add_argument("zipler", nargs="+", type=Path, help="telefondan gelen SayacOkuma_*.zip dosyaları")
    ap.add_argument("--hedef", type=Path, default=HEDEF, help=f"çıktı klasörü (varsayılan: {HEDEF})")
    a = ap.parse_args()                         # argümanları oku
    a.hedef.mkdir(parents=True, exist_ok=True)  # çıktı klasörünü aç (yoksa)
    for z in a.zipler:                          # her zip
        yeni, atlanan = zipi_ac(z, a.hedef)     # kopyala
        print(f"{z.name}: {yeni} yeni dosya, {atlanan} zaten vardı")   # rapor
    dogru, yanlis = tabloyu_yaz(a.hedef)        # tabloyu baştan üret
    print(f"Toplam kayıt: {dogru + yanlis} (doğru {dogru}, yanlış {yanlis}) → {a.hedef / 'etiketler.csv'}")


if __name__ == "__main__":                      # dosya doğrudan çalıştırılınca
    main()
