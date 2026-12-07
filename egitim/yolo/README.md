# Tambur bulucu: YOLO OBB eğitimi

Bu kılavuz kendi sayaç fotoğraflarınızla tambur bulucuyu eğitmeyi, sınamayı ve hatta bağlamayı anlatır.
Yayımlanan model (`modeller/tambur_obb.pt`) bu adımlarla eğitildi.

İçindekiler: [1. Neden YOLO OBB](#1-neden-yolo-obb) · [2. Etiket tanımı](#2-etiket-tanımı) ·
[3. Etiketleme](#3-etiketleme) · [4. Kurulum](#4-kurulum) · [5. Eğitim](#5-eğitim) ·
[6. Sonuçları okumak](#6-sonuçları-okumak) · [7. Dışa aktarma ve hatta bağlama](#7-dışa-aktarma-ve-hatta-bağlama) ·
[8. Çok fotoğrafı etiketlemek](#8-çok-fotoğrafı-etiketlemek) · [9. Sorun giderme](#9-sorun-giderme)

## 1. Neden YOLO OBB

YOLO (You Only Look Once) görüntüdeki nesneleri tek geçişte bulan bir nesne tespiti ağıdır. **OBB**
(oriented bounding box, döndürülmüş kutu) sürümü kutuyu açısıyla birlikte verir: eğik çekilmiş bir
sayaçta tambur eğik bir kutuyla sarılır, kutu düzleştirilerek kesilince OCR'a düz ve **paysız** bir
tambur şeridi gider. Dik kutu (detect) eğik tamburda köşelerde boşluk bırakır ve komşu yazıları
(seri no, barkod) kırpıntıya sokar.

| Model | Neden |
|---|---|
| `yolo11s-obb` (seçilen) | ~9,7 M parametre; işlemcide ~0,1–0,3 sn, telefonda (GPU, 640) ~175 ms; tambur kaçırma ve kutu kalitesi yeterli |
| `yolo11n-obb` | Daha hızlı ama tambur kaçırma / kötü kesme riski. Ancak büyük bir setle eğitilip aynı test setinde `11s` kadar iyi olduğu **ölçülürse** |
| Apache-2.0 alternatifleri (RF-DETR, D-FINE) | Ultralytics AGPL-3.0'dır; kapalı kaynak kullanım gerekiyorsa değerlendirin (etiketler taşınabilir) |

Girdi boyu **1024**: tambur fotoğrafta ince bir şerittir; 640'ta eğitimde yüksekliği birkaç piksele iner.
Çıkarımda telefonda 640 kullanılır; 1024 ile eğitilen model 640'ta saha setinde aynı doğrulukta ölçüldü.

## 2. Etiket tanımı

Tutarlılık model boyutundan daha önemlidir. Aynı nesne her fotoğrafta aynı biçimde kutulanmalı.

- **`0 tambur`:** endeks penceresindeki dönen hanelerin **tamamı**: siyah tam haneler ve kırmızı ondalık
  haneler birlikte. Kutu ilk hanenin sol kenarından son kırmızı hanenin sağ kenarına kadar uzanır,
  dikeyde hane bandına sıkıdır ve **banttan taşmaz**. `m³` yazısı ve hanelerin dışındaki çerçeve dahil
  değildir. Bazı markalarda bant ilk hanenin solunda boş pay içerir; bu pay kutuya alınmaz.
- Tambur görünüyorsa bulanık ya da okunmaz olsa bile etiketlenir: YOLO'nun işi *bulmak*, okumak değil.
  Kenardan kesikse görünen kısmı etiketlenir. Hiç görünmüyorsa kutu konmaz.
- Tamburu olmayan (ya da görünmeyen) fotoğrafın `.txt` dosyası **boş** bırakılır: modele "burada tambur
  yok" demeyi öğreten arka plan örneğidir.
- OBB'de kutunun yönü (0° / 180°) önemsizdir: hat, kırmızının hangi uçta olduğuna bakıp tamburu çevirir.

**Etiket biçimi (Ultralytics OBB):** her fotoğrafın yanında aynı adlı bir `.txt`; her satır bir kutu,
sınıf + 4 köşe, görselin enine ve boyuna oranlı (0–1):

```
<sınıf> x1 y1 x2 y2 x3 y3 x4 y4
0 0.365 0.521 0.620 0.518 0.621 0.539 0.366 0.542
```

Fotoğrafın EXIF yön bilgisi varsa (telefon "yan çektim" diyorsa) kutular **döndürülmüş** görüntünün
koordinatlarına yazılmalı ya da yön piksele işlenmeli; yoksa etiketler kayık görünür (§ 9).

## 3. Etiketleme

Önerilen araç: **[X-AnyLabeling](https://github.com/CVHub520/X-AnyLabeling)** (yerelde çalışır, OBB'yi
okur ve yazar, modelin tahminlerini taslak olarak yükleyip yalnızca düzeltme yapmaya izin verir).
Alternatifler: CVAT, Label Studio (kendi sunucunuzda Docker ile). Bulut etiketleme hizmetleri sayaç
fotoğrafları kişisel veri içerebildiği için önerilmez ([docs/VERI_VE_GIZLILIK.md](../../docs/VERI_VE_GIZLILIK.md)).

İlk birkaç yüz fotoğraf elle etiketlenir; sonra model destekli etiketlemeye geçilir (§ 8).

**Bölme:** doğrulama (val) için %10–20 ayrılır. **Aynı sayacın fotoğrafları** (aynı seri no / aynı
endeks) hem eğitime hem doğrulamaya düşmemeli; yoksa doğrulama başarısı yanıltıcı yüksek çıkar. Uçtan uca
başarıyı ölçeceğiniz **sınav seti** (ör. sahadan 150 fotoğraf) hiç eğitime girmez; kopyaları dosya
özetiyle (md5) ayıklayın.

Klasör yapısı:

```
veri/tambur_obb/                 (git dışı)
├── images/train/  images/val/
└── labels/train/  labels/val/
```

## 4. Kurulum

Eğitim NVIDIA GPU ister (işlemcide tur başına dakikalar sürer). Linux'ta:

```bash
python -m venv .venv-egitim && source .venv-egitim/bin/activate
# Sıra önemli: önce CUDA'nıza uygun PyTorch, sonra sabit sürümlü Ultralytics
pip install torch torchvision --index-url https://download.pytorch.org/whl/cu126
pip install ultralytics==8.4.212
python -c "import torch; print(torch.__version__, torch.cuda.is_available())"   # ... True
```

Önce Ultralytics kurulursa PyTorch varsayılan depodan, CUDA'nıza uymayan sürümle gelebilir. Sürümü
sabitlemek aynı komutun yarın da aynı sonucu vermesi içindir.

## 5. Eğitim

```bash
python egitim/yolo/egit.py veri/tambur_obb --ad tambur_v1
```

Uzun eğitimi SSH koparsa yarıda kalmasın diye arka planda başlatın:

```bash
nohup python -u egitim/yolo/egit.py veri/tambur_obb --ad tambur_v1 > egitim.log 2>&1 &
tail -f egitim.log                          # Ctrl+C yalnızca izlemeyi bırakır
python egitim/yolo/egit.py --surdur runs/tambur_v1/weights/last.pt   # yarım kaldıysa
```

| Argüman | Değer | Neden |
|---|---|---|
| model | `yolo11s-obb.pt` | DOTA'da ön eğitimli genel OBB ağırlığı. "Sıfırdan" = kendi eski modelinizden değil buradan başlamak. `yolo11s.pt` dik kutu modelidir, OBB'de kullanılamaz |
| `imgsz` | 1024 | Tambur ince bir şerit (§ 1) |
| `epochs` / `patience` | 150 / 40 | 40 tur doğrulama iyileşmezse durur |
| `batch` | 16 | 1024 px'te ~9,8 GB GPU belleği. Bellek yetmezse 8 |
| `cache` | `disk` | `ram` sonuçları tekrarlanamaz yapabiliyor. On binlerce fotoğrafta disk alanına bakın |
| `degrees` | 20 | Eğik çekimler; OBB'de kutu görselle birlikte döner |
| `fliplr` / `flipud` | 0 / 0 | Aynalanmış tamburda kırmızı haneler sola geçer: gerçekte olmayan sayaç |
| `close_mosaic` | 10 | Son 10 tur mozaiksiz, gerçek tek fotoğraflarla |
| `optimizer` | `auto` | Az güncellemede AdamW, çokta SGD seçer; on binlerce fotoğrafta SGD'ye geçmesi normaldir |
| `exist_ok` | False | Aynı adla ikinci koşu eskisinin üstüne yazmasın |

Yayımlanan modelin eğitimi: 851 fotoğraf (791 eğitim, 60 doğrulama), 150 tur, NVIDIA L4'te 42 dakika.

**Kendi modelinizden devam (ince ayar):** `--model runs/tambur_v1/weights/best.pt`. Veri büyük ölçüde
değiştiyse (ör. yeni sayaç tipleri, yeni sınıf) genel ağırlıktan sıfırdan eğitim daha temizdir.

## 6. Sonuçları okumak

`runs/<ad>/` içinde:

| Dosya | Ne gösterir |
|---|---|
| `weights/best.pt` | Doğrulamada en iyi turun modeli: **kullanılacak olan bu** |
| `weights/last.pt` | Son tur (sürdürmek için) |
| `results.csv` / `results.png` | Tur başına kayıplar (`box`, `cls`, `dfl`, OBB'de `angle`) ve metrikler |
| `labels.jpg` | Etiketlerin dağılımı; etiket hatası burada göze çarpar |
| `train_batch*.jpg` | Çoğaltılmış eğitim görselleri; tambur hâlâ tanınabilir olmalı |
| `val_batch*_labels.jpg` / `val_batch*_pred.jpg` | Doğrulamada gerçek kutular ve tahminler yan yana: **ilk bakılacak yer** |

Metrikler:

- **Kesinlik (P):** bulunan kutuların yüzde kaçı doğru. Düşükse model olmayan yerde tambur görüyor.
- **Duyarlılık (R):** gerçek tamburların yüzde kaçı bulundu. Düşükse tamburu kaçırıyor.
- **mAP50:** IoU ≥ 0,50'de ortalama kesinlik: "doğru yerde mi?". Tambur belirgin olduğu için hızla 0,95'i geçer.
- **mAP50-95:** IoU 0,50–0,95 ortalaması: "kutu **ne kadar sıkı**?". Asıl bakılacak metrik budur: kutu
  yarım hane bile kayarsa baştaki hane kesilebilir.

Üç katmanda sınayın:

1. **YOLO metriği** (yukarıda): kutular doğru mu?
2. **Gözle:** `yolo obb predict model=best.pt source=<klasör> imgsz=1024 save_crop=True` ile `crops/`
   klasörüne bakın: her kırpıntıda bütün haneler (siyah + kırmızı) görünüyor mu, kesik hane var mı?
3. **Asıl hedef, endeks doğruluğu:** `python araclar/degerlendir.py <sınav seti> --yerel --yolo runs/<ad>/weights/best.pt`.
   Başarı ölçütü: **tam doğru endeks artmalı, yanlış endeks artmamalı.**

## 7. Dışa aktarma ve hatta bağlama

**Sunucu ve komut satırı** `.pt` dosyasını doğrudan kullanır (işlemcide ~0,1–0,3 sn; ONNX/OpenVINO'ya
çevirmek gerekmedi). Yayımlamadan ya da başkasına vermeden önce dosyayı temizleyin: Ultralytics eğitim
makinesinin kullanıcı adını, klasör yollarını ve git bilgisini `.pt`'nin içine yazar.

```bash
python egitim/yolo/agirlik_temizle.py runs/tambur_v1/weights/best.pt modeller/tambur_obb.pt
# sunucu: docker compose restart   (modeller/ salt okunur bağlıdır; imaj yeniden derlenmez)
```

**Mobil** için LiteRT (TFLite) fp32'ye çevirin (yalnızca Linux/macOS ya da Docker):

```bash
python egitim/yolo/disa_aktar.py modeller/tambur_obb.pt --cikti modeller
# → modeller/tambur_yolo.tflite (640×640), modeller/tambur_yolo_serit.tflite (640×384)
```

Mobil paket girdi boyunu ve sınıf sayısını modelden okur; aynı biçimde dışa aktarılan yeni model kod
değişmeden çalışır. Tek sınıflı modelde çıktı `[1, 6, N]`, iki sınıflıda `[1, 7, N]`'dir; ikisi de çalışır.

## 8. Çok fotoğrafı etiketlemek

Binlerce kutu elle çizilmez; **model destekli etiketleme** döngüsü kurulur:

1. Elinizdeki en iyi `best.pt` ile yeni bir partiye (ör. 2.000 fotoğraf) taslak ürettirin:
   ```bash
   yolo obb predict model=best.pt source=yeni_parti/ imgsz=1024 conf=0.25 save_txt=True save_conf=True save=False
   ```
   `labels/*.txt` OBB biçimindedir ve X-AnyLabeling'e taslak olarak yüklenebilir.
2. **Yalnızca şüphelileri** elle kontrol edin: güveni düşük olanlar (< 0,6), tambur sayısı ≠ 1 olanlar,
   kutu en/boy oranı alışılmışın dışında olanlar, uçtan uca endeksi yanlış okunanlar. Kalanlardan her
   partide rastgele 50 tanesine bakın.
3. Düzeltilenleri veri setine ekleyip yeniden eğitin; her turda kontrol gereken oran düşer.

**Çeşitlilik sayıdan önemlidir:** her sayaç markası, ışık, açı, uzaklık, yansıma ve bulanıklık temsil
edilmeli. Binlerce benzer fotoğraf yerine birkaç bin çeşitli fotoğraf çoğu zaman yeter. Mobil örnek
uygulamanın okuma kayıtları (Doğru / Yanlış) sahadan etiketli veri toplamanın kolay bir yoludur
([mobil/ornek_uygulama/README.md](../../mobil/ornek_uygulama/README.md)).

**Planlanan iyileştirme:** kırmızı (ondalık) alanı YOLO'ya ayrı bir sınıf olarak öğretmek. Bugün sınır
renkten bulunuyor; kırmızının hiç görünmediği fotoğraflarda (flaş yansıması, çok soluk boya) renk yöntemi
güvenilir değil.

## 9. Sorun giderme

| Belirti | Neden / çözüm |
|---|---|
| `CUDA out of memory` | `batch` küçültün (8 ya da `-1` otomatik); aynı GPU'da başka iş (ör. vLLM) var mı (`nvidia-smi`)? |
| `DataLoader worker ... shared memory` | `workers` küçültün; Docker'da `--ipc=host` ya da `--shm-size=8g` |
| `No labels found` | `images`/`labels` klasör adları, `.txt` adları görselle aynı mı, `data.yaml` `path` doğru mu? |
| Etiketler kayık (`train_batch0.jpg`) | EXIF yönü: görsel piksel olarak döndürülmemiş (§ 2) |
| Etiket değişti ama sonuç aynı | `labels/*.cache` dosyalarını silin |
| `mAP50` yüksek, `mAP50-95` düşük | Kutular yerinde ama gevşek/kayık: etiket tutarlılığı (§ 2) |
| Doğrulama çok iyi, sahada kötü | Doğrulama sızıntısı (aynı sayaç iki tarafta) ya da saha fotoğrafları farklı (çözünürlük, sıkıştırma) |
| `Permission denied` (`runs/`) | Klasör Docker'dan kalma, root'a ait: başka bir `project` klasörü kullanın |
