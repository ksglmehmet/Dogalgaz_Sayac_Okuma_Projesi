# Sayaç okuma API servisinin imajı.
# Bu dosya bir "tarif"tir: `docker compose build` bunu okuyup içinde Python, paketler ve kodumuz
# bulunan bir imaj üretir. Konteyner bu imajdan çalışır. Modeller imaja GİRMEZ: compose.yaml
# ../modeller klasörünü konteynere salt okunur bağlar (yeni model = yalnızca dosya değişir).

# Temel imaj: resmi Python 3.12 "slim". Digest (@sha256:...) imajın içeriğinin parmak izidir, değişmez:
# aynı Dockerfile bugün ve 6 ay sonra aynı temel imajla derlenir. Güncellemek için:
#   docker pull python:3.12-slim && docker image inspect --format '{{index .RepoDigests 0}}' python:3.12-slim
FROM python:3.12-slim@sha256:b18b261e1b4974b4f321451ad5251ded85abb22c2b8b262da527dda1d031ab30

# PYTHONDONTWRITEBYTECODE: .pyc yazma. PYTHONUNBUFFERED: loglar beklemeden `docker logs`'a düşsün.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /srv

# 1. PyTorch'un yalnızca işlemci sürümü (GPU sürümünden ~2 GB küçük; servis YOLO'yu işlemcide çalıştırır).
RUN pip install --no-cache-dir --index-url https://download.pytorch.org/whl/cpu \
        torch==2.15.0+cpu torchvision==0.29.2+cpu

# 2. Paketimiz ve bağımlılıkları. Önce yalnızca paket tanımı kopyalanır: kod değişip bağımlılıklar
#    değişmezse Docker bu yavaş adımı önbellekten kullanır.
COPY pyproject.toml README.md ./
COPY sayac_okuma/__init__.py sayac_okuma/__init__.py
RUN pip install --no-cache-dir ".[sunucu,yerel]" \
 # ultralytics bağımlılık olarak "opencv-python"u da kurar; o paket ekran kütüphanesi (libGL) ister ve
 # slim imajda yoktur. Kaldırılıp ekransız sürüm yeniden kurulur (ikisi aynı "cv2" klasörünü paylaşır).
 && pip uninstall -y opencv-python \
 && pip install --no-cache-dir --force-reinstall --no-deps opencv-python-headless==5.0.0.93

# YOLO_CONFIG_DIR: ultralytics ayar dosyasını yazacağı yer (servis kullanıcısının ev klasörü yok).
# YOLO_OFFLINE: ultralytics internete bakmasın (sürüm denetimi, telemetri); model dosyası yerelde.
ENV YOLO_CONFIG_DIR=/tmp/Ultralytics \
    YOLO_OFFLINE=true

# Güvenlik: servisi root olarak değil, yetkisiz bir kullanıcıyla çalıştır.
RUN useradd --system --uid 10001 sayac

# Kodun kendisi (en sık değişen kısım en sonda).
COPY --chown=sayac:sayac sayac_okuma/ sayac_okuma/
RUN pip install --no-cache-dir --no-deps .

USER sayac
EXPOSE 30002

# uvicorn: FastAPI uygulamasını çalıştıran web sunucusu. sayac_okuma.api:app → api.py'deki "app".
CMD ["uvicorn", "sayac_okuma.api:app", "--host", "0.0.0.0", "--port", "30002"]
