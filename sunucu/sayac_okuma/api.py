"""Sayaç okuma HTTP servisi (FastAPI).

Akış (hat.py):
  1. Dosya kontrolü (boş 400, çok büyük 413, görsel değil 400).
  2. YOLO tamburu bulur (en güvenli "tambur" kutusu, güven ≥ YOLO_GUVEN). Bulamazsa endeks null.
  3. Tambur düzleştirilip kesilir; kırmızı (ondalık) alanın başladığı yer piksel renginden bulunur.
     Bulunamazsa OCR yapılmaz, endeks null, uyari "ondalik_alan_bulunamadi".
  4. Kırmızının solu OCR'a TEK kez gönderilir (ONNX ya da vLLM, OCR_MOTORU ayarı).
  5. Okunan bütün rakamlar endekstir: G4'te 5, G16 ve üstünde 6–7 hane; baştaki sıfır dahil.

Uç noktalar:
  POST /sayac-oku  → Fotoğraf alır. Cevap: endeks, uyari, sure_sn, adimlar
                     uyari: null | "tambur_bulunamadi" | "ondalik_alan_bulunamadi" | "endeks_okunamadi"
                            | "dusuk_ocr_guveni" (OCR güveni < OCR_EN_AZ_GUVEN, varsayılan 0,85)
                     ?ham=true: süre sınırı yok, sona "teshis" (YOLO kutuları, OCR'ın ham metni) eklenir.
  GET  /health     → Servis ayakta mı? Anahtar istemez (izleme araçları için).
  Belgeler: /docs (Swagger arayüzü), docs/API.md.

Örnek istek:
  curl -F foto=@sayac.jpg -H "Authorization: Bearer <SAYAC_API_KEY>" http://localhost:30002/sayac-oku
"""
import asyncio                                  # süre sınırı ve sıra kapısı
import hmac                                     # API anahtarını sabit sürede karşılaştırmak için
import io                                       # baytları dosya gibi okumak için
import logging                                  # log satırları (docker compose logs)
import time                                     # süre ölçmek için
from contextlib import asynccontextmanager      # açılış/kapanış işleri için

import httpx                                    # vLLM'e eşzamansız HTTP isteği (ve onun hata türleri)
from fastapi import Depends, FastAPI, File, HTTPException, UploadFile
from fastapi.concurrency import run_in_threadpool   # işlemci işini ayrı iş parçacığında çalıştırır
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from PIL import Image, UnidentifiedImageError   # dosyanın görsel olup olmadığını anlamak için

from . import __version__, ayarlar, hat         # sürüm, ayarlar, okuma hattı

log = logging.getLogger("uvicorn.error")        # uvicorn'un log kanalı; satırlar docker logs'ta görünür

bulucu = None                                   # YOLO tambur bulucu; açılışta yüklenir (testler sahtesini koyar)
ocr_oku = None                                  # async jpeg → (metin, güven); açılışta kurulur (testler sahtesini koyar)
istemci: httpx.AsyncClient | None = None        # vLLM'e bağlanan ortak HTTP istemcisi (yalnızca vllm motorunda)
kapi: asyncio.Semaphore | None = None           # aynı anda en fazla N istek hatta girer (kabul kontrolü)


def ocr_kur():
    """OCR_MOTORU ayarına göre okuma fonksiyonunu kurar."""
    global istemci
    if ayarlar.OCR_MOTORU == "onnx":
        from .ocr import RakamOcr
        motor = RakamOcr(ayarlar.OCR_MODEL)     # model dosyası yüklenir, biçimi denetlenir

        async def oku(jpeg):
            return await run_in_threadpool(motor.oku, jpeg)   # işlemci işi, olay döngüsünü tıkamasın
        return oku, f"onnx ({ayarlar.OCR_MODEL})"
    if ayarlar.OCR_MOTORU == "vllm":
        from .ocr import VllmOcr
        sinir = httpx.Limits(max_connections=ayarlar.VLLM_BAGLANTI_SINIRI)   # en fazla açık bağlantı
        istemci = httpx.AsyncClient(timeout=ayarlar.VLLM_ZAMAN_ASIMI, limits=sinir)
        motor = VllmOcr(istemci, ayarlar.VLLM_URL, ayarlar.MODEL_ADI, ayarlar.VLLM_API_KEY,
                        ayarlar.OCR_EN_FAZLA_TOKEN, ayarlar.MODEL_TEKRAR_CEZASI)
        return motor.oku, f"vllm ({ayarlar.VLLM_URL}, {ayarlar.MODEL_ADI})"
    raise RuntimeError(f"OCR_MOTORU 'onnx' ya da 'vllm' olmalı, verilen: {ayarlar.OCR_MOTORU!r}")


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Servis açılırken: anahtarı denetler, modelleri yükler, sıra kapısını kurar. Kapanırken bağlantıları kapatır."""
    global bulucu, ocr_oku, kapi
    if not ayarlar.SAYAC_API_KEY:
        # Anahtarsız bir servis ağdaki herkese açık olurdu. Bunu bilerek engelliyoruz.
        raise RuntimeError("SAYAC_API_KEY ortam değişkeni boş. .env dosyasını kontrol et (env.example).")
    if bulucu is None:                          # testler sahte bulucu koyduysa yükleme
        from .yolo import TamburBulucu
        bulucu = await run_in_threadpool(TamburBulucu, ayarlar.YOLO_MODEL, ayarlar.YOLO_GORSEL, ayarlar.YOLO_CIHAZ)
    motor = "test"
    if ocr_oku is None:                         # testler sahte OCR koyduysa kurma
        ocr_oku, motor = ocr_kur()
    kapi = asyncio.Semaphore(ayarlar.ESZAMANLI_MODEL_ISTEGI)
    log.info("Sayaç okuma %s: YOLO %s (%s, %s px, güven ≥ %s), OCR %s, süre sınırı %s sn, aynı anda %s istek",
             __version__, ayarlar.YOLO_MODEL, ayarlar.YOLO_CIHAZ, ayarlar.YOLO_GORSEL, ayarlar.YOLO_GUVEN,
             motor, ayarlar.ISTEK_SURE_SINIRI, ayarlar.ESZAMANLI_MODEL_ISTEGI)
    yield                                       # servis burada çalışır
    if istemci is not None:
        await istemci.aclose()                  # kapanışta bağlantıları kapat


app = FastAPI(title="Doğalgaz Sayaç Okuma", version=__version__, lifespan=lifespan,
              description="Sayaç fotoğrafından endeksi okur: YOLO → kırmızı sınır → OCR. Belgeler: docs/API.md")

if ayarlar.CORS_IZINLI_KAYNAKLAR:               # CORS yalnızca izinli kaynak verildiyse açılır
    app.add_middleware(CORSMiddleware, allow_origins=ayarlar.CORS_IZINLI_KAYNAKLAR,
                       allow_methods=["GET", "POST"], allow_headers=["*"])

bearer = HTTPBearer(auto_error=False)           # "Authorization: Bearer <anahtar>" başlığını okur


def anahtar_kontrol(kimlik: HTTPAuthorizationCredentials | None = Depends(bearer)) -> None:
    """İstekteki anahtar SAYAC_API_KEY değilse 401. compare_digest sabit sürede karşılaştırır."""
    if kimlik is None or not hmac.compare_digest(kimlik.credentials.encode(), ayarlar.SAYAC_API_KEY.encode()):
        raise HTTPException(status_code=401, detail="Geçersiz veya eksik API anahtarı",
                            headers={"WWW-Authenticate": "Bearer"})


@app.get("/health")
def health() -> dict:
    """Servis ayaktaysa {"durum": "ok"} döner. Modeller açılışta yüklenir; yüklenemezse servis hiç açılmaz."""
    return {"durum": "ok", "surum": __version__}


@app.post("/sayac-oku", dependencies=[Depends(anahtar_kontrol)])
async def sayac_oku(foto: UploadFile = File(...), ham: bool = False) -> dict:
    """Bir sayaç fotoğrafından endeksi okur. `foto`: multipart dosya (curl'de -F foto=@dosya.jpg)."""
    baslangic = time.perf_counter()
    adimlar = []                                                 # servisin bu fotoğrafta yaptığı işler

    # 1) Dosya kontrolü
    veri = await foto.read()
    if not veri:
        raise HTTPException(status_code=400, detail="Dosya boş")
    if len(veri) > ayarlar.EN_BUYUK_DOSYA:
        raise HTTPException(status_code=413, detail="Dosya çok büyük")
    try:
        gorsel = Image.open(io.BytesIO(veri))
        boyut = list(gorsel.size)                                # [en, boy] piksel
        gorsel.verify()                                          # gerçekten bir görsel mi?
    except (UnidentifiedImageError, OSError):
        raise HTTPException(status_code=400, detail="Dosya bir görsel değil")
    adimlar.append({"ad": "dosya_kontrolu", "aciklama": "Dosya alındı; geçerli bir görsel.",
                    "bayt": len(veri), "boyut_px": boyut})

    # Sıra kapısı: aynı anda en fazla ESZAMANLI_MODEL_ISTEGI istek; yer açılmazsa 503
    try:
        await asyncio.wait_for(kapi.acquire(), timeout=ayarlar.KUYRUK_BEKLEME_SN)
    except asyncio.TimeoutError:
        log.warning("Meşgul, sıraya alınamadı: %s", foto.filename)
        raise HTTPException(status_code=503, detail="Servis meşgul, birazdan tekrar deneyin",
                            headers={"Retry-After": "1"})

    # 2–5) Okuma; süre sınırı aşılırsa 504 (ham=true teşhis modunda sınır yok)
    kalan = None                                                 # None = sınırsız
    if ayarlar.ISTEK_SURE_SINIRI and not ham:
        kalan = max(0.0, ayarlar.ISTEK_SURE_SINIRI - (time.perf_counter() - baslangic))

    async def oku():
        bulgu = await run_in_threadpool(hat.tambur_hazirla, veri, bulucu, ayarlar.YOLO_GUVEN)
        return await hat.sonuclandir(bulgu, ocr_oku, adimlar, ayarlar.OCR_EN_AZ_GUVEN)

    try:
        endeks, uyari, teshis = await asyncio.wait_for(oku(), timeout=kalan)
    except asyncio.TimeoutError:
        log.warning("Süre sınırı aşıldı (%s sn): %s", ayarlar.ISTEK_SURE_SINIRI, foto.filename)
        raise HTTPException(status_code=504, detail=f"İstek {ayarlar.ISTEK_SURE_SINIRI} sn içinde "
                                                    "tamamlanamadı, tekrar deneyin")
    except httpx.HTTPError as e:                                 # vLLM kapalı ya da hata döndü
        raise HTTPException(status_code=502, detail=f"OCR modeline ulaşılamadı: {type(e).__name__}")
    finally:
        kapi.release()                                           # her durumda yeri bırak

    if uyari:                                                    # endeks yoksa nedenini log'a yaz
        log.warning("Endeks yok (%s): %s | ocr: %r", uyari, foto.filename, (teshis["ocr_ham"] or "")[:200])
    return hat.cevap_olustur(adimlar, endeks, uyari, baslangic, teshis if ham else None)
