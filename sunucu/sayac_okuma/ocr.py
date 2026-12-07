"""OCR motorları: kırmızının solundaki kırpıntıdan rakamları okur.

İki motor var, ikisi de aynı girdiyi alır (kırpıntının JPEG 95 baytları) ve okunan metni döner:

1. RakamOcr (ONNX, varsayılan): ince ayarlı PP-OCRv6 small tanıma modeli, ONNX Runtime ile işlemcide.
   Model yalnızca "boş + 10 rakam" olasılığını verir (egitim/ocr/rakam_onnx.py). Telefondaki paketle
   aynı model ve aynı hesap (mobil/sayac_okuma_hatti/lib/src/hat/ocr.dart). GPU gerekmez; ~20 MB.
2. VllmOcr: PaddleOCR-VL-1.6, vLLM'in OpenAI uyumlu /v1/chat/completions ucu üzerinden ("OCR:" görevi).
   GPU ister. Projenin ilk sunucu kurulumu buydu.

Ölçüm (aynı kırpıntılar, sahada çekilmiş 136 fotoğraf, tam doğru endeks): ince ayarlı ONNX %89,0,
PaddleOCR-VL %82,4 (docs/OLCUMLER.md). Bu yüzden varsayılan ONNX'tir.
"""
import base64                                   # görseli vLLM isteğine metin olarak gömmek için
import math                                     # yukarı yuvarlama (ceil)
import threading                                # ONNX oturumunu aynı anda tek isteğe kullandırmak için

import cv2                                      # JPEG'i açmak ve ölçeklemek için
import numpy as np                              # sayı dizileri

OCR_BOY = 48                                    # modelin beklediği yükseklik (PaddleOCR: rec_image_shape 3×48×W)
OCR_EN_FAZLA_EN = 3200                          # en fazla genişlik (PaddleOCR Android SDK: MAX_IMG_W)
RAKAM_SINIF = 11                                # model çıktısı: sınıf 0 = boş (CTC blank), 1..10 = '0'..'9'


def on_isle(bgr):
    """Kırpıntıyı modele hazırlar: RGB, boy 48, oran korunur, x/127,5 − 1, [1, 3, 48, en].

    PaddleOCR Android SDK'sının RecPreprocessor'ı ile aynıdır; Dart'taki ocrGirdisi() da bunu yapar.
    """
    rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)  # model RGB bekler (OpenCV BGR açar)
    boy, en = rgb.shape[:2]                     # kırpıntının boyu ve eni
    yeni_en = min(math.ceil(OCR_BOY * en / boy), OCR_EN_FAZLA_EN)   # oranı koruyarak yeni en (yukarı yuvarla)
    kucuk = cv2.resize(rgb, (yeni_en, OCR_BOY), interpolation=cv2.INTER_LINEAR)   # ölçekle
    x = kucuk.astype(np.float32) / 127.5 - 1.0  # 0..255 → −1..1
    return np.ascontiguousarray(x.transpose(2, 0, 1)[None])   # [boy, en, kanal] → [1, kanal, boy, en]


def ctc_coz(olasilik):
    """CTC çözme: her zaman adımında en olası sınıf; boş (0) ve art arda tekrar atılır.

    olasilik: [adım, 11] dizi (softmax sonrası). Döner: (rakamlar, güven). Güven = okunan rakamların
    olasılık ortalaması. Araya boş girince tekrar eden rakam kalır: "0 0 _ 0" → "00".
    """
    secim = olasilik.argmax(axis=1)             # her adımda en olası sınıf
    metin, guvenler, onceki = [], [], -1        # okunan rakamlar, olasılıkları, önceki sınıf
    for t, sinif in enumerate(secim):           # her zaman adımı
        if sinif != 0 and sinif != onceki:      # boş değil ve bir önceki adımın tekrarı değil
            metin.append(str(sinif - 1))        # sınıf 1 = '0', sınıf 10 = '9'
            guvenler.append(float(olasilik[t, sinif]))   # o adımdaki olasılık
        onceki = sinif                          # tekrar kontrolü için sakla
    return "".join(metin), (float(np.mean(guvenler)) if guvenler else 0.0)


class RakamOcr:
    """İnce ayarlı rakam OCR'ı (ONNX Runtime, işlemci). Bir kez yüklenir, her istekte oku() çağrılır."""

    def __init__(self, model_yolu, is_parcacigi=4):
        import onnxruntime as ort               # burada içe alınır: vLLM kullanan kurulum onnxruntime istemesin
        secenek = ort.SessionOptions()          # çalıştırma ayarları
        secenek.intra_op_num_threads = is_parcacigi   # telefondaki gibi 4 çekirdek
        self.oturum = ort.InferenceSession(str(model_yolu), secenek, providers=["CPUExecutionProvider"])
        self.girdi = self.oturum.get_inputs()[0].name   # girdinin adı modelden okunur (bugün "x")
        self.kilit = threading.Lock()           # aynı oturumu aynı anda tek iş parçacığı kullansın
        bos = np.full((OCR_BOY, 160, 3), 128, np.uint8)   # gri deneme görüntüsü
        sinif = self._calistir(bos).shape[1]    # ısınma + biçim denetimi
        if sinif != RAKAM_SINIF:                # 11 sınıf değilse yanlış model verilmiştir
            raise ValueError(f"OCR modeli [1, adım, {RAKAM_SINIF}] çıktı vermeli (boş + 10 rakam); bu model "
                             f"{sinif} sınıf veriyor. Yalnızca-rakam modeli: egitim/ocr/rakam_onnx.py")

    def _calistir(self, bgr):
        """Modeli çalıştırır; [adım, 11] olasılık döner."""
        with self.kilit:                        # ONNX Runtime oturumu iş parçacığı güvenli olsa da sıra kısa
            return self.oturum.run(None, {self.girdi: on_isle(bgr)})[0][0]

    def oku(self, jpeg):
        """Kırpıntının JPEG baytlarını okur. Döner: (rakamlar, güven)."""
        bgr = cv2.imdecode(np.frombuffer(jpeg, np.uint8), cv2.IMREAD_COLOR)   # JPEG → BGR (model JPEG 95 ile eğitildi)
        return ctc_coz(self._calistir(bgr))


class VllmOcr:
    """PaddleOCR-VL'yi vLLM üzerinden çağırır (eşzamansız). httpx istemcisi dışarıdan verilir (bağlantı havuzu)."""

    def __init__(self, istemci, url, model_adi, api_anahtari="", en_fazla_token=256, tekrar_cezasi=1.1):
        self.istemci = istemci                  # httpx.AsyncClient
        self.url = url                          # ör. http://127.0.0.1:30001/v1/chat/completions
        self.model_adi = model_adi              # vLLM'deki --served-model-name
        self.api_anahtari = api_anahtari        # vLLM'in kendi anahtarı (boşsa anahtarsız)
        self.en_fazla_token = en_fazla_token    # kırmızının solu 5–7 hane; 256 bol
        self.tekrar_cezasi = tekrar_cezasi      # model aynı rakamı döngüye sokmasın (1.1 ölçümle seçildi)

    async def oku(self, jpeg):
        """Görseli "OCR:" göreviyle gönderir. Döner: (okunan metin, None); VL modeli güven vermez."""
        resim = "data:image/jpeg;base64," + base64.b64encode(jpeg).decode()   # görseli metne çevir
        govde = {
            "model": self.model_adi,
            "temperature": 0.0,                 # her seferinde aynı cevap
            "max_tokens": self.en_fazla_token,  # cevap en çok bu kadar uzun
            "repetition_penalty": self.tekrar_cezasi,
            "messages": [{"role": "user", "content": [
                {"type": "image_url", "image_url": {"url": resim}},
                {"type": "text", "text": "OCR:"},   # PaddleOCR-VL görevi: düz metin oku
            ]}],
        }
        basliklar = {"Authorization": f"Bearer {self.api_anahtari}"} if self.api_anahtari else {}
        cevap = await self.istemci.post(self.url, json=govde, headers=basliklar)
        cevap.raise_for_status()                # 4xx/5xx gelirse hata (API 502'ye çevirir)
        return cevap.json()["choices"][0]["message"]["content"].strip(), None
