"""Testlerin ortak parçaları: çizilmiş sayaç görüntüleri ve sahte YOLO.

Gerçek sayaç fotoğrafı kullanılmaz (depoya fotoğraf girmez). Bunun yerine tambur çizilir:
gri zemin, siyah tambur, beyaz "hane" çizgileri ve sağda kırmızı ondalık alan.
"""
import os

os.environ.setdefault("SAYAC_API_KEY", "test")  # api.py açılışta boş anahtarı reddeder

import cv2                                      # görüntü çizmek ve JPEG'e çevirmek için
import numpy as np                              # piksel dizisi

KOSELER = [[100, 200], [500, 200], [500, 250], [100, 250]]   # çizilen tamburun 4 köşesi (400×50)


def sayac_resmi(kirmizi="sag"):
    """Gri zeminde 400×50 tambur: 0–320 siyah (haneler), 320–400 kırmızı (ondalık). kirmizi: sag | sol | yok."""
    foto = np.full((600, 800, 3), 180, np.uint8)                 # gri zemin
    foto[200:250, 100:500] = (20, 20, 20)                        # siyah tambur
    for i in range(5):                                           # beş beyaz "hane" çizgisi
        foto[210:240, 120 + i * 60:130 + i * 60] = (240, 240, 240)
    if kirmizi == "sag":
        foto[200:250, 420:500] = (30, 30, 200)                   # BGR: kırmızı ondalık alan sağda
    if kirmizi == "sol":
        foto[200:250, 100:180] = (30, 30, 200)                   # kırmızı solda (tambur ters gelmiş)
    return foto


def mavi_tonlu_resim(kirmizi=True):
    """Mavi tonlu, soluk tambur (ekrandan çekilmiş gibi): açık zemin, koyu haneler, sağda soluk kırmızı."""
    foto = np.full((600, 800, 3), 180, np.uint8)                 # gri zemin
    foto[200:250, 100:500] = (175, 170, 150)                     # BGR: mavi tonlu beyaz rakam zemini
    for i in range(5):                                           # beş koyu "hane" çizgisi
        foto[210:240, 120 + i * 60:130 + i * 60] = (60, 55, 45)
    if kirmizi:
        foto[200:250, 420:500] = (165, 150, 170)                 # soluk kırmızı: HSV doygunluğu ~30 (< 40)
    return foto


def jpeg_bayt(foto):
    """OpenCV görüntüsünü JPEG baytına çevirir (yüklenecek dosya)."""
    return cv2.imencode(".jpg", foto)[1].tobytes()


class SahteBulucu:
    """YOLO yerine: verilen kutuları döner (yolo.TamburBulucu.bul ile aynı biçim)."""

    def __init__(self, kutular):
        self.kutular = kutular                                   # [(sınıf adı, güven, köşeler)]

    def bul(self, foto):
        return [{"sinif": s, "guven": g, "kose": k} for s, g, k in self.kutular]
