// OCR (PP-OCRv6 small, ince ayarlı) için ön işleme ve CTC çözme. Saf Dart.
// Python karşılığı: sunucu/sayac_okuma/ocr.py on_isle() ve ctc_coz() (PaddleOCR Android SDK'sının yöntemi).

import 'dart:typed_data'; // Float32List

import 'goruntu.dart'; // Goruntu, boyutlandir

const ocrBoy = 48; // modelin beklediği yükseklik (SDK: FIXED_HEIGHT)
const ocrEnFazlaEn = 3200; // en fazla genişlik (SDK: MAX_IMG_W)

/// OCR girdisi: tensör ve genişliği.
class OcrGirdisi {
  final Float32List tensor; // [1, 3, 48, en], RGB, −1..1
  final int en; // girdinin genişliği
  OcrGirdisi(this.tensor, this.en);
}

/// Kırpıntıyı modele hazırlar: boy 48, oran korunur, x/127,5 − 1, kanal önce.
OcrGirdisi ocrGirdisi(Goruntu kirpinti) {
  var en = (ocrBoy * kirpinti.en / kirpinti.boy).ceil(); // oranı koruyarak yeni en (yukarı yuvarla)
  if (en > ocrEnFazlaEn) en = ocrEnFazlaEn; // çok uzunsa sınırla
  final k = boyutlandir(kirpinti, en, ocrBoy); // INTER_LINEAR ile ölçekle
  final alan = en * ocrBoy; // bir kanalın eleman sayısı
  final t = Float32List(3 * alan); // tensör
  for (var i = 0; i < alan; i++) {
    t[i] = k.rgb[i * 3] / 127.5 - 1.0; // kırmızı kanal
    t[alan + i] = k.rgb[i * 3 + 1] / 127.5 - 1.0; // yeşil kanal
    t[2 * alan + i] = k.rgb[i * 3 + 2] / 127.5 - 1.0; // mavi kanal
  }
  return OcrGirdisi(t, en);
}

/// Okuma sonucu: rakamlar ve güven (okunan rakamların olasılık ortalaması).
class OcrSonucu {
  final String metin;
  final double guven;
  OcrSonucu(this.metin, this.guven);
}

/// CTC çözme ("yalnızca rakam"): her zaman adımında en olası sınıf; boş (0) ve art arda tekrar atılır.
/// [olasilik] [adim × 11] düz dizi: sınıf 0 = boş, 1..10 = '0'..'9' (rakam_ocr.onnx'in çıktısı).
OcrSonucu ctcCoz(Float32List olasilik, int adim) {
  const sinif = 11; // boş + 10 rakam
  final metin = StringBuffer(); // okunan rakamlar
  var guvenTop = 0.0, guvenSay = 0; // güven ortalaması için
  var onceki = -1; // önceki adımın sınıfı
  for (var t = 0; t < adim; t++) {
    var enIyi = 0; // bu adımda en olası sınıf
    for (var c = 1; c < sinif; c++) {
      if (olasilik[t * sinif + c] > olasilik[t * sinif + enIyi]) enIyi = c;
    }
    if (enIyi != 0 && enIyi != onceki) {
      metin.write(enIyi - 1); // sınıf 1 = '0', sınıf 10 = '9'
      guvenTop += olasilik[t * sinif + enIyi]; // o adımdaki olasılık
      guvenSay++;
    }
    onceki = enIyi; // tekrar kontrolü için sakla
  }
  return OcrSonucu(metin.toString(), guvenSay > 0 ? guvenTop / guvenSay : 0.0);
}
