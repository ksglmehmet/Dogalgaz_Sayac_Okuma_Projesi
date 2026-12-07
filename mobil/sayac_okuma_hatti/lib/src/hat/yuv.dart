// Canlı kamera karesi: YUV420'den RGB'ye çevirme (yalnızca hedef şerit), dik telefona göre döndürme ve
// netlik ölçümü. Saf Dart; bilgisayarda test edilebilir (test/yuv_test.dart).
//
// Kamera kareleri "YUV420" biçiminde gelir: Y = parlaklık (her piksel), U ve V = renk (her 2×2 piksele bir).
// Kamera sensörü telefona yan monte edilmiştir (çoğunda 90°); telefon dik tutulunca kareyi bu açı kadar
// saat yönünde döndürmek gerekir, yoksa YOLO tamburu dik görür.
//
// "Hedef şerit": ekranda tamburun hizalanacağı yatay bant (dik karede tam en × boyun bir kısmı). Yalnızca bu
// bant RGB'ye çevrilip YOLO'ya verilir: daha az iş ve tambur girdide daha büyük görünür.

import 'dart:typed_data'; // Uint8List

import 'goruntu.dart'; // Goruntu

/// Kameradan gelen tek kare (camera paketinin CameraImage'ından kopyalanır; isolate'e gönderilebilir).
class KameraKaresi {
  final int en, boy; // sensör yönündeki boyut
  final Uint8List y, u, v; // üç düzlem
  final int ySatir; // Y düzleminde bir satırın bayt sayısı (eninden büyük olabilir)
  final int uvSatir; // U/V düzleminde bir satırın bayt sayısı
  final int uvPiksel; // U/V'de iki komşu piksel arası bayt (1 ya da 2)
  final int donme; // sensör açısı (derece, saat yönü): 0, 90, 180, 270
  final double seritUst, seritBoy; // hedef şerit: dik karede üst kenar ve boy (karenin boyuna oranı)
  KameraKaresi(this.en, this.boy, this.y, this.u, this.v, this.ySatir, this.uvSatir, this.uvPiksel, this.donme,
      {this.seritUst = 0, this.seritBoy = 1});

  bool get _dik => donme == 90 || donme == 270; // 90/270'te en ve boy yer değiştirir
  int get dikEn => _dik ? boy : en; // dik (ekrandaki) karenin eni
  int get dikBoy => _dik ? en : boy; // dik karenin boyu
  int get _y0 => (seritUst * dikBoy).round().clamp(0, dikBoy - 1); // şeridin üst satırı (dik karede)
  int get _y1 => ((seritUst + seritBoy) * dikBoy).round().clamp(_y0 + 1, dikBoy); // alt satır (hariç)

  /// Dik karedeki (ox, oy) pikselinin sensördeki yeri.
  (int, int) sensorde(int ox, int oy) {
    switch (donme) {
      case 90:
        return (oy, boy - 1 - ox);
      case 180:
        return (en - 1 - ox, boy - 1 - oy);
      case 270:
        return (en - 1 - oy, ox);
      default:
        return (ox, oy);
    }
  }
}

/// 0–255'e sığdırır.
int _bayt(double x) => x < 0 ? 0 : (x > 255 ? 255 : x.round());

/// Hedef şeridi RGB'ye çevirir (dik telefona göre döndürülmüş).
/// Döner: (şerit görüntüsü, şeridin dik karedeki üst satırı, dik karenin eni, dik karenin boyu).
/// Renk dönüşümü JPEG'in (JFIF, tam aralık) formülüdür; Android kamerasının YUV'u bu aralıktadır.
(Goruntu, int, int, int) kareyiCevir(KameraKaresi k) {
  final cEn = k.dikEn, y0 = k._y0, y1 = k._y1; // şeridin eni ve satır aralığı
  final g = Goruntu.bos(cEn, y1 - y0);
  for (var oy = y0; oy < y1; oy++) {
    for (var ox = 0; ox < cEn; ox++) {
      final (sx, sy) = k.sensorde(ox, oy); // sensördeki karşılığı
      final yy = k.y[sy * k.ySatir + sx]; // parlaklık
      final uvi = (sy >> 1) * k.uvSatir + (sx >> 1) * k.uvPiksel; // renk örneğinin yeri (2×2'de bir)
      final uu = k.u[uvi] - 128, vv = k.v[uvi] - 128; // renk farkları (−128..127)
      final p = ((oy - y0) * cEn + ox) * 3; // çıktıdaki yer
      g.rgb[p] = _bayt(yy + 1.402 * vv); // kırmızı
      g.rgb[p + 1] = _bayt(yy - 0.344136 * uu - 0.714136 * vv); // yeşil
      g.rgb[p + 2] = _bayt(yy + 1.772 * uu); // mavi
    }
  }
  return (g, y0, cEn, k.dikBoy);
}

/// Şeridin netliği: parlaklık üzerinde Laplace süzgecinin varyansı (kenarlar keskinse büyük, bulanıksa küçük).
/// El titremesi ve odak kayması görüntüyü bulanıklaştırır; en net kare bu sayıyla seçilir.
/// Hız için her 2. satır ve sütuna bakılır (yaklaşık 1–3 ms).
double netlik(KameraKaresi k) {
  var top = 0.0, kare = 0.0; // toplam ve kareler toplamı (varyans için)
  var say = 0; // bakılan piksel sayısı
  for (var oy = k._y0 + 1; oy < k._y1 - 1; oy += 2) {
    for (var ox = 1; ox < k.dikEn - 1; ox += 2) {
      final (sx, sy) = k.sensorde(ox, oy); // sensördeki yer
      if (sx < 1 || sy < 1 || sx >= k.en - 1 || sy >= k.boy - 1) continue; // kenar pikseli
      final i = sy * k.ySatir + sx; // Y düzlemindeki yeri
      // Laplace: 4 × merkez − dört komşu (sensör yönünde; döndürme sonucu değiştirmez)
      final l = 4 * k.y[i] - k.y[i - 1] - k.y[i + 1] - k.y[i - k.ySatir] - k.y[i + k.ySatir];
      top += l;
      kare += l * l;
      say++;
    }
  }
  if (say == 0) return 0;
  final ort = top / say;
  return kare / say - ort * ort; // varyans
}
