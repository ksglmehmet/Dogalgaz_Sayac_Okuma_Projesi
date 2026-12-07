"""Tambur işleri: fotoğrafı açmak, YOLO kutusunu kesmek, kırmızı (ondalık) sınırı bulmak.

Bu dosyadaki fonksiyonlar model çağırmaz; yalnızca OpenCV ve numpy kullanır. Bu yüzden testleri
modelsiz yazılabilir (tests/test_tambur.py). Mobil paketteki Dart karşılığı satır satır aynıdır:
mobil/sayac_okuma_hatti/lib/src/hat/tambur.dart (eşdeğerlik: araclar/esdeger/).

Kırmızı sınır OCR ile değil, piksel RENGİNDEN bulunur:
  soldaki siyah hanelerde kırmızı yoktur; kırmızı zemin ya da kırmızı çerçeve başlayınca
  sütunlardaki kırmızı oranı birden artar. En büyük artışın olduğu sütun sınırdır.

İki yöntem art arda denenir ("karma"):
  1. göreli: her sütunun ortalama a* değeri (Lab renk uzayı, yeşil − / kırmızı +) tamburun en az kırmızı
     sütunlarına göre ölçülür. Mavi/yeşil ton ya da soluk renk bütün tamburu birlikte kaydırdığı için
     sabit eşikten daha dayanıklıdır.
  2. mutlak: HSV eşiği, önce canlı sonra soluk kırmızı. Göreli yöntem kırmızı bulamazsa (renk farkı
     çok küçükse) kullanılır.
  Ölçüm (834 etiketli fotoğraf, ince ayarlı OCR, tam doğru endeks): yalnız mutlak 788 → karma 809;
  yapay mavi tonda 679 → 743, yeşil tonda 700 → 780. Ayrıntı: docs/OLCUMLER.md.
"""
import io                                       # baytları dosya gibi okumak için
import re                                       # metinden rakamları ayıklamak için

import cv2                                      # OpenCV: görüntü işleme (kesme, döndürme, renk)
import numpy as np                              # sayı dizileri (görüntü = piksel dizisi)
from PIL import Image, ImageOps                 # fotoğrafı açmak ve EXIF yönünü uygulamak için

# Kırmızı arama iki turda: önce canlı kırmızı, bulunamazsa soluk kırmızı.
# (ad, en az doygunluk 0–255, kırmızıya geçişte en az artış 0–1)
KIRMIZI_TURLARI = [("canlı", 100, 0.08), ("soluk", 40, 0.06)]

# Göreli yöntemin eşikleri (ölçümden önce seçildi, ölçüme göre ayarlanmadı):
GORELI_EN_AZ_KONTRAST = 6.0                     # kırmızı alan ile rakam alanı arasında en az a* farkı
GORELI_EN_AZ_ARTIS = 0.35                       # 0–1'e ölçeklenmiş kırmızılıkta geçişte en az artış
GORELI_EN_AZ_PARLAKLIK = 40                     # bundan karanlık pikseller (siyah rakam, gölge) sayılmaz (L, 0–255)


def fotograf_ac(bayt):
    """Yüklenen dosyayı açar, telefonun yön bilgisini uygular, OpenCV biçiminde (BGR) döner."""
    pil = Image.open(io.BytesIO(bayt))                 # baytlardan fotoğraf
    pil = ImageOps.exif_transpose(pil)                 # telefon "yan çektim" dediyse düzelt
    rgb = np.asarray(pil.convert("RGB"))               # piksel dizisine çevir (renk sırası RGB)
    return cv2.cvtColor(rgb, cv2.COLOR_RGB2BGR)        # OpenCV renkleri BGR sırasıyla tutar


def tamburu_kes(foto, koseler):
    """Eğik (döndürülmüş) kutuyu düzleştirip keser; pay eklenmez, uzun kenar yatay olur."""
    (cx, cy), (en, boy), aci = cv2.minAreaRect(np.float32(koseler))   # kutunun merkezi, boyutu, açısı
    if en < boy:                                       # kutu dik duruyorsa
        en, boy, aci = boy, en, aci + 90               # yatay yap: kenarları değiştir, 90° çevir
    if aci >= 90:                                      # açıyı -90..90 aralığına getir
        aci -= 180                                     # (yoksa kırpıntı baş aşağı çıkabilir)
    if aci < -90:
        aci += 180
    dondur = cv2.getRotationMatrix2D((cx, cy), aci, 1.0)   # kutuyu düz yapacak döndürme
    dondur[0, 2] += en / 2 - cx                        # döndürdükten sonra kutuyu sol üst köşeye kaydır
    dondur[1, 2] += boy / 2 - cy
    boyut = (max(1, int(en)), max(1, int(boy)))        # çıktı görselinin eni ve boyu
    return cv2.warpAffine(foto, dondur, boyut, flags=cv2.INTER_LINEAR,
                          borderMode=cv2.BORDER_REPLICATE)   # taşan yeri kenar pikseliyle doldur


def kirmizi_sinir_bul(tambur, en_az_doygunluk, en_az_artis):
    """Tek tur: kırmızının başladığı sütunu bulur. Bulamazsa None döner."""
    hsv = cv2.cvtColor(tambur, cv2.COLOR_BGR2HSV)      # renkleri ton / doygunluk / parlaklık olarak ayır
    ton, doygunluk, parlaklik = cv2.split(hsv)         # üç ayrı tablo
    kirmizi_ton = (ton <= 12) | (ton >= 160)           # OpenCV'de ton 0–180; kırmızı iki uçta
    kirmizi = kirmizi_ton & (doygunluk >= en_az_doygunluk) & (parlaklik >= 50)   # gri ve karanlık sayılmaz
    oran = kirmizi.mean(axis=0)                        # her sütunda kırmızı piksel oranı (0–1)
    yumusat = max(3, len(oran) // 80)                  # küçük gürültüyü bastırmak için pencere
    oran = np.convolve(oran, np.ones(yumusat) / yumusat, mode="same")   # komşu sütunlarla ortala
    genislik = len(oran)                               # tamburun piksel eni

    if oran.sum() < 0.02 * genislik:                   # neredeyse hiç kırmızı yoksa
        return None                                    # sınır yok

    agirlik_merkezi = (np.arange(genislik) * oran).sum() / oran.sum()   # kırmızının ortalama yeri
    ters = bool(agirlik_merkezi < 0.4 * genislik)      # kırmızı soldaysa kırpıntı 180° ters gelmiş
    if ters:
        oran = oran[::-1]                              # sütunları tersten oku

    pencere = max(4, genislik // 8)                    # karşılaştırılacak sol/sağ bölgenin eni
    en_iyi_artis, sinir, esik = 0.0, None, 0.0         # şimdiye kadarki en iyi aday
    for x in range(int(0.25 * genislik), int(0.9 * genislik)):   # en az 1–2 hane solda kalır
        sol = oran[max(0, x - pencere):x].mean()       # x'in solundaki ortalama kırmızılık
        sag = oran[x:x + pencere].mean()               # x'in sağındaki ortalama kırmızılık
        if sag - sol > en_iyi_artis:                   # daha büyük bir artış bulunduysa
            en_iyi_artis, sinir, esik = sag - sol, x, (sol + sag) / 2   # adayı güncelle

    if en_iyi_artis < en_az_artis:                     # artış çok küçükse kırmızı yok say
        return None

    for x in range(max(0, sinir - pencere // 2), sinir + pencere // 2):   # sınırı inceltmek için
        if oran[x] >= esik:                            # kırmızılığın yarı yola ulaştığı ilk sütun
            sinir = x                                  # asıl sınır burası
            break

    return {"x": int(sinir), "ters": ters, "artis": round(float(en_iyi_artis), 2)}


def kirmizi_sinir_mutlak(tambur):
    """Mutlak yöntem (HSV eşiği): önce canlı, bulamazsa soluk kırmızıyla dener. Sonuç: {x, ters, artis, tur} ya da None."""
    for tur, en_az_doygunluk, en_az_artis in KIRMIZI_TURLARI:
        sonuc = kirmizi_sinir_bul(tambur, en_az_doygunluk, en_az_artis)
        if sonuc:                                      # bu turda bulunduysa
            sonuc["tur"] = tur                         # hangi turda bulunduğunu da yaz
            return sonuc
    return None                                        # iki turda da kırmızı yok


def kirmizi_sinir_goreli(tambur):
    """Göreli yöntem: kırmızılığı tamburun kendi içinde karşılaştırır. Sonuç: {x, ters, artis, tur, kontrast} ya da None."""
    lab = cv2.cvtColor(tambur, cv2.COLOR_BGR2LAB)      # Lab: L parlaklık, a* yeşil↔kırmızı, b* mavi↔sarı
    parlaklik = lab[..., 0].astype(np.float32)         # L (0–255)
    a = lab[..., 1].astype(np.float32) - 128           # a*: 0 nötr, + kırmızı, − yeşil
    gecerli = parlaklik >= GORELI_EN_AZ_PARLAKLIK      # siyah rakamlar ve gölge sayılmaz (renkleri güvenilmez)
    say = gecerli.sum(axis=0)                          # her sütunda geçerli piksel sayısı
    profil = np.where(say > 0, (a * gecerli).sum(axis=0) / np.maximum(say, 1), np.nan)   # sütunun ortalama a*'ı
    if np.isnan(profil).all():                         # bütün tambur karanlık
        return None                                    # sınır yok
    profil = np.where(np.isnan(profil), np.nanmedian(profil), profil)   # karanlık sütunlara ortanca değeri ver
    genislik = len(profil)                             # tamburun piksel eni
    yumusat = max(3, genislik // 80)                   # yumuşatma penceresi (mutlak yöntemle aynı)
    dolgulu = np.pad(profil, yumusat, mode="edge")     # kenarlara uç değeri ekle (kenarda değer düşmesin)
    profil = np.convolve(dolgulu, np.ones(yumusat) / yumusat, mode="same")[yumusat:-yumusat]   # komşularla ortala
    taban = np.percentile(profil, 10)                  # en az kırmızı sütunlar (rakam alanı)
    tepe = np.percentile(profil, 90)                   # en çok kırmızı sütunlar (ondalık alan)
    kontrast = tepe - taban                            # iki alan arasındaki a* farkı
    if kontrast < GORELI_EN_AZ_KONTRAST:               # fark çok küçükse kırmızı alan seçilemiyor
        return None
    oran = np.clip((profil - taban) / kontrast, 0, 1)  # 0 (taban) – 1 (tepe) arasına ölçekle

    agirlik_merkezi = (np.arange(genislik) * oran).sum() / oran.sum()   # kırmızının ortalama yeri
    ters = bool(agirlik_merkezi < 0.4 * genislik)      # kırmızı soldaysa kırpıntı 180° ters gelmiş
    if ters:
        oran = oran[::-1]                              # sütunları tersten oku

    pencere = max(4, genislik // 8)                    # karşılaştırılacak sol/sağ bölgenin eni
    en_iyi_artis, sinir, esik = 0.0, None, 0.0         # şimdiye kadarki en iyi aday
    for x in range(int(0.25 * genislik), int(0.9 * genislik)):   # en az 1–2 hane solda kalır
        sol = oran[max(0, x - pencere):x].mean()       # x'in solundaki ortalama kırmızılık
        sag = oran[x:x + pencere].mean()               # x'in sağındaki ortalama kırmızılık
        if sag - sol > en_iyi_artis:                   # daha büyük bir artış bulunduysa
            en_iyi_artis, sinir, esik = sag - sol, x, (sol + sag) / 2   # adayı güncelle

    if en_iyi_artis < GORELI_EN_AZ_ARTIS:              # belirgin bir geçiş yok
        return None

    for x in range(max(0, sinir - pencere // 2), sinir + pencere // 2):   # sınırı inceltmek için
        if oran[x] >= esik:                            # kırmızılığın yarı yola ulaştığı ilk sütun
            sinir = x                                  # asıl sınır burası
            break

    return {"x": int(sinir), "ters": ters, "artis": round(float(en_iyi_artis), 2), "tur": "göreli",
            "kontrast": round(float(kontrast), 1)}


def kirmizi_sinir(tambur):
    """Karma: önce göreli yöntem, kırmızı bulamazsa mutlak (canlı, soluk). Sonuç: {x, ters, artis, tur, …} ya da None."""
    return kirmizi_sinir_goreli(tambur) or kirmizi_sinir_mutlak(tambur)


def kirmizinin_solu(tambur, sinir):
    """Tamburu gerekirse 180° çevirir ve kırmızının solunu keser (endeks bu parçadadır)."""
    if sinir["ters"]:                                  # kırmızı solda çıktıysa
        tambur = cv2.rotate(tambur, cv2.ROTATE_180)    # kırpıntıyı düz çevir
    return tambur[:, :max(1, sinir["x"] - 2)]          # sınırın 2 piksel solundan kes (çerçeve girmesin)


def jpeg(goruntu):
    """Görüntüyü OCR modeline gönderilecek JPEG baytlarına çevirir (kalite 95)."""
    return cv2.imencode(".jpg", goruntu, [cv2.IMWRITE_JPEG_QUALITY, 95])[1].tobytes()


def rakamlar(metin):
    """Metindeki rakamları sırayla birleştirir: '015595' -> '015595', '0 1 5' -> '015'."""
    return re.sub(r"\D", "", metin or "")
