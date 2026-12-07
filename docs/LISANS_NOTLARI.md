# Lisans notları

> Bu belge hukuki görüş değildir; projenin lisans seçiminin gerekçesini ve bağımlılıkların lisanslarını
> özetler. Ticari ya da kapalı kaynak kullanımdan önce kendi hukuk biriminize danışın.

## Bu depo: AGPL-3.0

Kod, belgeler ve yayımlanan modeller **GNU Affero General Public License v3.0** ile lisanslıdır
([LICENSE](../LICENSE)).

**Neden AGPL?** Tambur bulucu [Ultralytics YOLO](https://github.com/ultralytics/ultralytics) ile eğitildi ve
sunucu onu kullanır. Ultralytics AGPL-3.0'dır ve [lisans sayfasına](https://www.ultralytics.com/license)
göre bu kapsam Ultralytics ile eğitilen modelleri ve onları kullanan yazılımı da içerir. AGPL, yazılımı
dağıtan **ya da ağ üzerinden hizmet olarak sunan** kişiden, kullanıcılara tam kaynak kodunu aynı lisansla
sunmasını ister. Proje bu yükümlülüğü karşılamak için açık kaynak yayımlandı.

**Sizin için anlamı:**

- Kodu ve modelleri kullanabilir, değiştirebilir, dağıtabilirsiniz.
- Değiştirilmiş bir sürümü dağıtırsanız (ör. bir APK) ya da ağ üzerinden hizmet olarak sunarsanız
  (ör. bu servisi kendi kullanıcılarınıza açarsanız), **değiştirilmiş kaynak kodunu** aynı lisansla o
  kullanıcılara sunmanız gerekir.
- Kapalı kaynak ticari kullanım için seçenekler: Ultralytics'in kurumsal lisansı ya da tambur bulucuyu
  Apache-2.0 lisanslı bir modelle (ör. RF-DETR, D-FINE) yeniden eğitmek. Etiketler (OBB) taşınabilir;
  kesme, kırmızı sınır ve OCR kısımları YOLO'ya bağlı değildir.

## Bağımlılıklar ve modeller

| Bileşen | Kullanıldığı yer | Lisans |
|---|---|---|
| [Ultralytics](https://github.com/ultralytics/ultralytics) (YOLO11) | tambur bulucu eğitimi ve sunucuda çıkarım | AGPL-3.0 |
| `yolo11s-obb.pt` başlangıç ağırlığı | tambur bulucunun ön eğitimi | AGPL-3.0 (Ultralytics) |
| [PaddleOCR](https://github.com/PaddlePaddle/PaddleOCR) (PP-OCRv6 small) | rakam okuyucunun başlangıç ağırlığı ve eğitim kodu | Apache-2.0 |
| [PaddlePaddle](https://github.com/PaddlePaddle/Paddle), paddle2onnx | OCR eğitimi ve dönüşümü | Apache-2.0 |
| [PaddleOCR-VL](https://huggingface.co/PaddlePaddle/PaddleOCR-VL) | isteğe bağlı OCR motoru (`vllm`) | Apache-2.0 (model kartına bakın) |
| [vLLM](https://github.com/vllm-project/vllm) | isteğe bağlı OCR sunucusu | Apache-2.0 |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) | OCR çıkarımı (sunucu, mobil) | MIT |
| [OpenCV](https://github.com/opencv/opencv) | görüntü işleme | Apache-2.0 |
| [PyTorch](https://github.com/pytorch/pytorch) | YOLO çalıştırma | BSD-3-Clause |
| [FastAPI](https://github.com/fastapi/fastapi), [Uvicorn](https://github.com/encode/uvicorn), [HTTPX](https://github.com/encode/httpx) | HTTP servisi | MIT / BSD-3-Clause / BSD-3-Clause |
| [Pillow](https://github.com/python-pillow/Pillow), NumPy | görüntü açma, diziler | MIT-CMU / BSD-3-Clause |
| [LiteRT](https://github.com/google-ai-edge/LiteRT), [tflite_flutter](https://pub.dev/packages/tflite_flutter) | mobilde YOLO | Apache-2.0 |
| [onnxruntime (Dart)](https://pub.dev/packages/onnxruntime), [image](https://pub.dev/packages/image), [camera](https://pub.dev/packages/camera), [image_picker](https://pub.dev/packages/image_picker) | mobil paket ve örnek uygulama | izin verici lisanslar (MIT / BSD-3-Clause); her paketin pub.dev sayfasında |
| Flutter | mobil | BSD-3-Clause |

Lisansları değişebilir; bağımlılık sürümünü yükseltirken kendi lisans sayfalarını denetleyin.
