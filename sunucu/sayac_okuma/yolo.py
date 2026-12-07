"""Tambur bulucu: Ultralytics YOLO OBB (döndürülmüş kutu) modelini yükler ve fotoğraftaki kutuları verir.

Model eğik tamburu eğik kutuyla bulur; kutunun 4 köşesi tambur.tamburu_kes()'e gider ve tambur
düzleştirilerek kesilir. Model ağırlıkları: modeller/README.md (indir) ya da egitim/yolo/ (kendin eğit).

Lisans: Ultralytics AGPL-3.0'dır. Bu proje de AGPL-3.0 ile yayımlanır (LICENSE, docs/LISANS_NOTLARI.md).
"""
import threading                                # YOLO'yu aynı anda tek isteğe kullandırmak için

import numpy as np                              # boş görüntüyle ısınma için

TAMBUR_SINIFI = "tambur"                        # modelin tambur sınıfının adı (sınıf 0)


class TamburBulucu:
    """YOLO modelini bir kez yükler; bul() her fotoğrafta kutuları döner."""

    def __init__(self, model_yolu, gorsel=1024, cihaz="cpu"):
        from ultralytics import YOLO            # burada içe alınır: testler ultralytics'siz çalışabilsin
        self.model = YOLO(str(model_yolu))      # .pt (ya da ultralytics'in okuduğu başka bir biçim)
        self.gorsel = gorsel                    # YOLO'ya verilen görsel boyu (model 1024 ile eğitildi)
        self.cihaz = cihaz                      # "cpu" ya da GPU numarası ("0")
        self.kilit = threading.Lock()           # ultralytics'in tahmin nesnesi iş parçacıkları arasında güvenli değil
        bos = np.zeros((640, 640, 3), np.uint8) # siyah görüntü
        self.model.predict(bos, imgsz=gorsel, device=cihaz, verbose=False)   # ısınma: ilk istek yavaş olmasın

    def bul(self, foto):
        """foto: BGR görüntü. Döner: [{"sinif", "guven", "kose": [[x, y] × 4]}], güveni 0,25 üstü kutular."""
        with self.kilit:                        # aynı anda tek istek YOLO'yu kullanır (~0,1 sn, sıra kısa kalır)
            r = self.model.predict(foto, imgsz=self.gorsel, conf=0.25, device=self.cihaz, verbose=False)[0]
        return [{"sinif": r.names[int(s)], "guven": round(float(g), 3), "kose": k.tolist()}
                for k, s, g in zip(r.obb.xyxyxyxy.cpu().numpy(), r.obb.cls.tolist(), r.obb.conf.tolist())]


def tambur_sec(kutular, en_az_guven=0.50):
    """Kutulardan güveni en_az_guven ve üstü olan en güvenli tamburu seçer; yoksa None.

    Modelde başka sınıf varsa (ör. eski iki sınıflı modelde "barkod") yok sayılır.
    """
    tamburlar = [k for k in kutular if k["sinif"] == TAMBUR_SINIFI and k["guven"] >= en_az_guven]
    return max(tamburlar, key=lambda k: k["guven"]) if tamburlar else None
