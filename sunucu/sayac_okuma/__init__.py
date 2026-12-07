"""Doğalgaz sayacı fotoğrafından endeks okuma: YOLO (tambur) → kırmızı sınır (renk) → OCR (rakam).

Modüller:
  tambur  modelsiz görüntü işleri (kesme, kırmızı sınır)      ocr  OCR motorları (ONNX, vLLM)
  yolo    tambur bulucu (Ultralytics YOLO OBB)                  hat  okuma hattı (servis ve araçlar ortak)
  api     HTTP servisi (FastAPI)                                cli  komut satırı: sayac-oku foto.jpg
"""
__version__ = "1.0.0"
