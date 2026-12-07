# Kurulum

Üç kullanım biçimi var; hepsinde önce modelleri indirin (depo kökünde):

```bash
git clone https://github.com/ksglmehmet/Dogalgaz_Sayac_Okuma_Projesi
cd Dogalgaz_Sayac_Okuma_Projesi
python modeller/indir.py --sunucu        # tambur_obb.pt + rakam_ocr.onnx (~41 MB)
```

## 1. Komut satırı (sunucusuz, en hızlı deneme)

Python 3.11+ gerekir. GPU gerekmez.

```bash
python -m venv .venv
source .venv/bin/activate                # Windows: .venv\Scripts\activate
pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu   # PyTorch, yalnızca işlemci
pip install -e "sunucu[yerel]"
sayac-oku sayac.jpg --ayrinti
sayac-oku fotolar/ --json sonuc.jsonl --kaydet inceleme/
```

`--kaydet` her fotoğrafın düz kesilmiş tamburunu ve OCR'a giden parçasını PNG olarak yazar; yanlış okumanın
nedenini görmenin en kısa yolu.

## 2. HTTP servisi (Docker)

```bash
cd sunucu
cp env.example .env
# .env içine: SAYAC_API_KEY=<openssl rand -hex 32 çıktısı>
docker compose up -d --build             # ilk derleme birkaç dakika (PyTorch CPU ~1,7 GB imaj)
docker compose logs -f                   # "Sayaç okuma 1.0.0: YOLO ... OCR onnx ..." satırını bekleyin
curl http://localhost:30002/health
curl -F foto=@sayac.jpg -H "Authorization: Bearer <anahtar>" http://localhost:30002/sayac-oku
```

- Modeller imaja girmez; `../modeller` klasörü konteynere salt okunur bağlanır. Yeni model: dosyayı
  değiştirin, `docker compose restart`.
- Ayarlar `.env` ile (`env.example` ve [`sayac_okuma/ayarlar.py`](../sunucu/sayac_okuma/ayarlar.py)).
  Ayar değişince `docker compose up -d --force-recreate`; doğrulamak için
  `docker compose exec api printenv | grep OCR_`.
- Servis ağa açılacaksa önüne TLS sonlandıran bir ters vekil (nginx, Caddy, Traefik) koyun; anahtar düz
  HTTP'de açık gider.

### Docker'sız servis

```bash
pip install -e "sunucu[sunucu,yerel]"
export SAYAC_API_KEY=... YOLO_MODEL=modeller/tambur_obb.pt OCR_MODEL=modeller/rakam_ocr.onnx
uvicorn sayac_okuma.api:app --host 0.0.0.0 --port 30002
```

### vLLM ile (PaddleOCR-VL, NVIDIA GPU)

Varsayılan ONNX motoru ölçümlerde daha doğru okudu ([OLCUMLER.md](OLCUMLER.md)); VL'yi kendi verinizde
daha iyi ölçerseniz:

```bash
# .env'e ekleyin: VLLM_API_KEY=<openssl rand -hex 32>
docker compose -f compose.yaml -f compose.vllm.yaml up -d --build
```

NVIDIA Container Toolkit gerekir. vLLM argümanları:

| Argüman | Değer | Anlamı |
|---|---|---|
| `--gpu-memory-utilization` | 0.45 | GPU belleğinin en çok bu oranını kullan (ağırlıklar + KV önbelleği); aynı kartta başka iş (ör. YOLO eğitimi) için yer kalır |
| `--max-num-seqs` | 224 | Aynı anda işlenen en çok istek; üst güvenlik sınırı. Asıl sınır servisin kabul kapısıdır (`ESZAMANLI_MODEL_ISTEGI`) |
| `--max-num-batched-tokens` | 16384 | Bir adımda işlenen en çok token (toplu işleme verimi) |
| `--disable-prefix-caching` | | OCR isteklerinin ortak öneki yok; önbellek fayda vermez |
| `--mm-processor-cache-gb` | 0 | Her görsel farklı; görsel ön işleme önbelleği gereksiz |
| `--trust-remote-code` | | PaddleOCR-VL'nin mimarisi transformers'ta hazır değil; model deposundaki kod kullanılır |

vLLM'i ağa açmayın: `--api-key` bazı uçları korumaz. Bu kurulumda vLLM'e yalnızca API konteyneri Docker
ağı içinden ulaşır.

## 3. Mobil (Flutter paketi)

[MOBIL.md](MOBIL.md).

## Testler

```bash
pip install -e "sunucu[test]"            # modeller gerekmez: YOLO ve OCR sahte nesneyle değiştirilir
cd sunucu && pytest -q
```

Mobil: `cd mobil/sayac_okuma_hatti && flutter test`.

## Sorun giderme

| Belirti | Neden / çözüm |
|---|---|
| Servis açılmıyor: `SAYAC_API_KEY ortam değişkeni boş` | `.env` dosyası yok ya da anahtar boş |
| `YOLO modeli bulunamadı` / `No such file` | `python modeller/indir.py --sunucu` çalıştı mı, `modeller/` doğru bağlı mı |
| `OCR modeli [1, adım, 11] çıktı vermeli` | `rakam_ocr.onnx` yerine PaddleOCR'ın ham modeli verilmiş: `egitim/ocr/rakam_onnx.py` |
| `ImportError: libGL.so.1` | `opencv-python` kurulmuş; `pip uninstall opencv-python && pip install opencv-python-headless` |
| Sürekli 503 | Kabul kapısı dolu: istemci tekrar denemiyor ya da donanım yetmiyor (`araclar/yuk_testi.py` ile ölçün) |
| 502 (vllm motoru) | vLLM açılmadı ya da anahtar uyuşmuyor: `docker compose logs vllm-ocr` |
