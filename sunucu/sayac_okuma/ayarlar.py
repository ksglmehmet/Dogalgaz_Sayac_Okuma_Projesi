"""Servisin ayarları.

Bütün ayarlar ortam değişkenlerinden (environment variables) okunur. Docker'da bu değişkenler
compose.yaml'daki `env_file: .env` satırıyla konteynere verilir. Böylece anahtar gibi gizli bilgiler
koda yazılmaz, git'e girmez. Örnek dosya: env.example.

Değerlerin çoğu ölçümle seçildi; gerekçeleri yanlarında ve docs/TASARIM_KARARLARI.md'de.
"""
import os


def _liste(ad, varsayilan):
    """Virgülle ayrılmış ortam değişkenini listeye çevirir (boşlar atılır)."""
    return [k.strip() for k in os.environ.get(ad, varsayilan).split(",") if k.strip()]


# --- Bu servise gelen istekleri korumak için ---------------------------------------
# İstemcilerin "Authorization: Bearer <anahtar>" başlığında göndermesi gereken anahtar.
# Boş bırakılırsa servis açılmaz (api.py, açılışta denetlenir). Üretmek için: openssl rand -hex 32
SAYAC_API_KEY = os.environ.get("SAYAC_API_KEY", "")

# --- YOLO (tambur bulucu) ----------------------------------------------------------
# Model dosyası. Docker'da compose.yaml bunu ../modeller/ klasöründen salt okunur bağlar.
YOLO_MODEL = os.environ.get("YOLO_MODEL", "/srv/modeller/tambur_obb.pt")

# YOLO hangi cihazda çalışsın: "cpu" ya da GPU numarası ("0"). İşlemcide ~0,1–0,3 sn sürer.
YOLO_CIHAZ = os.environ.get("YOLO_CIHAZ", "cpu")

# YOLO'ya verilen görselin boyu (px). Model 1024 ile eğitildi: tambur ince bir şerit,
# 640'ta yüksekliği birkaç piksele iniyor.
YOLO_GORSEL = int(os.environ.get("YOLO_GORSEL", "1024"))

# Tambur sayılacak kutunun en az güveni (0–1). Altındaki kutu yok sayılır, endeks null döner.
YOLO_GUVEN = float(os.environ.get("YOLO_GUVEN", "0.50"))

# --- OCR (rakam okuma) -------------------------------------------------------------
# Hangi motor okusun: "onnx" (ince ayarlı küçük model, işlemci, GPU gerekmez; varsayılan)
# ya da "vllm" (PaddleOCR-VL, vLLM sunucusu üzerinden, GPU). Karşılaştırma: docs/OLCUMLER.md.
OCR_MOTORU = os.environ.get("OCR_MOTORU", "onnx").strip().lower()

# "onnx" motorunun model dosyası (boş + 10 rakam çıktılı; modeller/README.md).
OCR_MODEL = os.environ.get("OCR_MODEL", "/srv/modeller/rakam_ocr.onnx")

# OCR güveni (0–1, okunan rakamların olasılık ortalaması) bunun altındaysa endeks dönmez:
# endeks null, uyari "dusuk_ocr_guveni". Yalnızca "onnx" motorunda (VL güven vermez). 0 verilirse kapalı.
# 0,85 ölçümle seçildi (saha seti, 150 fotoğraf): 3 yanlış okuma engellendi, hiçbir doğru okuma kaybolmadı.
# Eşik aynı sette seçildiği için iyimserdir; kendi verinizde ölçün (docs/OLCUMLER.md § OCR güven eşiği).
OCR_EN_AZ_GUVEN = float(os.environ.get("OCR_EN_AZ_GUVEN", "0.85"))

# "vllm" motoru: vLLM'in OpenAI uyumlu adresi, modelin sunulduğu ad ve (varsa) vLLM'in kendi anahtarı.
# vLLM anahtarı yalnızca bu servis ile vLLM arasında kullanılır; istemciler bilmez.
VLLM_URL = os.environ.get("VLLM_URL", "http://127.0.0.1:30001/v1/chat/completions")
MODEL_ADI = os.environ.get("MODEL_ADI", "PaddlePaddle/PaddleOCR-VL-1.6")
VLLM_API_KEY = os.environ.get("VLLM_API_KEY", "")

# Modelden cevap için en fazla bekleme (sn). HTTP bağlantısının teknik üst sınırıdır; asıl iş kuralı
# aşağıdaki ISTEK_SURE_SINIRI'dir.
VLLM_ZAMAN_ASIMI = float(os.environ.get("VLLM_ZAMAN_ASIMI", "60"))

# vLLM repetition_penalty: model aynı rakamı döngüye sokmasın. 1.0 kapalı; 1.1 ölçümle seçildi.
MODEL_TEKRAR_CEZASI = float(os.environ.get("MODEL_TEKRAR_CEZASI", "1.1"))

# Endeks okumasında VL modelinin en fazla token'ı. Kırmızının solu yalnızca 5–7 hane; 256 bol.
OCR_EN_FAZLA_TOKEN = int(os.environ.get("OCR_EN_FAZLA_TOKEN", "256"))

# vLLM'e aynı anda açık tutulacak en fazla bağlantı (vLLM'deki --max-num-seqs ile uyumlu).
VLLM_BAGLANTI_SINIRI = int(os.environ.get("VLLM_BAGLANTI_SINIRI", "256"))

# --- Süre sınırı (iş kuralı) -------------------------------------------------------
# Bir istek bu kadar saniyede tamamlanmazsa beklenmez; istemciye 504 döner, istemci tekrar dener.
# 0 verilirse sınır kapalıdır (yalnızca kapasite ölçümü için).
ISTEK_SURE_SINIRI = float(os.environ.get("ISTEK_SURE_SINIRI", "6"))

# --- Kabul kontrolü (admission control) --------------------------------------------
# Okuma hattına AYNI ANDA girebilecek en fazla istek. Neden gerekli:
#   vLLM gelen her isteği hemen işlemeye başlar ve GPU'yu hepsine paylaştırır. 200 istek birden
#   girince her biri ~15–20 sn sürer; süre sınırıyla HİÇBİRİ yetişemez (ölçüldü: 1200 isteğin
#   1200'ü 504). Aynı anda az istek gönderilirse her biri hızlı biter.
# Sayı dolduysa yeni istek en fazla KUYRUK_BEKLEME_SN kadar sırada bekler; yer açılmazsa hemen 503
# ("meşgul, tekrar deneyin") alır. Böylece kimse uzun beklemez ve donanım yetişemeyecek işlere harcanmaz.
# 8 değeri NVIDIA L4 + PaddleOCR-VL ile ölçüldü (8: 5,9 istek/sn, hiç 504 yok; 24: 5,3 istek/sn, 51 tane 504).
# Donanım ya da OCR motoru değişirse yeniden ölçülmeli (araclar/yuk_testi.py).
ESZAMANLI_MODEL_ISTEGI = int(os.environ.get("ESZAMANLI_MODEL_ISTEGI", "8"))
KUYRUK_BEKLEME_SN = float(os.environ.get("KUYRUK_BEKLEME_SN", "1.0"))

# --- Yükleme sınırları ------------------------------------------------------------
# Çok büyük dosyaları reddetmek için üst sınır (bayt). 15 MB, telefon fotoğrafı için bol.
EN_BUYUK_DOSYA = int(os.environ.get("EN_BUYUK_DOSYA", str(15 * 1024 * 1024)))

# --- CORS (tarayıcıdan erişim) -------------------------------------------------------
# Tarayıcı, bir web sayfasının başka bir adrese (bu servise) istek atmasına ancak o adres
# "izin veriyorum" derse göz yumar. curl, Python, mobil uygulama gibi istemciler CORS'a bakmaz.
# Virgülle ayrılmış kaynak listesi. Varsayılan boş: tarayıcıdan erişim kapalı. "*" = her kaynak.
# Güvenlik notu: CORS anahtar kontrolünü atlatmaz; her istek yine Bearer anahtarı ister.
CORS_IZINLI_KAYNAKLAR = _liste("CORS_IZINLI_KAYNAKLAR", "")
