// Görüntü işleme yardımcıları (saf Dart; Flutter'a bağlı değil, bilgisayarda da çalışır).
//
// Sunucudaki hat (sunucu/sayac_okuma/tambur.py) OpenCV kullanır. Telefonda aynı sonucu almak için burada OpenCV'nin
// kullandığımız üç işlemi aynı hesapla yeniden yazdık:
//   - cv2.resize(INTER_LINEAR)      → boyutlandir()
//   - cv2.warpAffine(INTER_LINEAR, BORDER_REPLICATE) → afinKes()
//   - cv2.cvtColor(BGR2HSV) (8 bit) → hsv()
// OpenCV bu işlemleri "sabit noktalı" tam sayılarla yapar; biz de aynı tam sayı hesabını yaptık ki piksel
// değerleri en çok ±1 farklı çıksın. Doğrulama: tool/esdeger.dart (Python'daki kırpıntılarla karşılaştırır).

import 'dart:math' as math; // floor, cos, sin gibi matematik fonksiyonları
import 'dart:typed_data'; // Uint8List, Float32List: hızlı sayı dizileri

/// Bellekteki RGB görüntü: her piksel 3 bayt (kırmızı, yeşil, mavi), satır satır.
class Goruntu {
  final int en; // genişlik (piksel)
  final int boy; // yükseklik (piksel)
  final Uint8List rgb; // en * boy * 3 bayt

  Goruntu(this.en, this.boy, this.rgb); // kurucu: hazır diziyi sarar

  /// Boş (siyah) görüntü üretir.
  factory Goruntu.bos(int en, int boy) => Goruntu(en, boy, Uint8List(en * boy * 3));
}

/// float32 yuvarlaması: OpenCV bazı ara değerleri 32 bitlik float tutar; aynısını yapmak için.
double f32(double x) => (Float32List(1)..[0] = x)[0];

/// Tam sayıyı [alt, ust] aralığına sıkıştırır.
int _sinirla(int x, int alt, int ust) => x < alt ? alt : (x > ust ? ust : x);

/// cv2.resize(..., interpolation=cv2.INTER_LINEAR) ile aynı hesap (8 bit görüntü).
///
/// Her hedef pikselin kaynaktaki karşılığı (x + 0,5) * ölçek − 0,5'tir; iki komşu piksel ağırlıkla
/// karıştırılır. Ağırlıklar 2048'lik tam sayılardır (OpenCV: INTER_RESIZE_COEF_BITS = 11).
Goruntu boyutlandir(Goruntu kaynak, int yeniEn, int yeniBoy) {
  if (yeniEn == kaynak.en && yeniBoy == kaynak.boy) return kaynak; // boyut aynıysa dokunma
  const bir = 2048; // ağırlıkların "1" değeri
  final olcekX = 1.0 / (yeniEn / kaynak.en); // OpenCV: scale_x = 1 / inv_scale_x
  final olcekY = 1.0 / (yeniBoy / kaynak.boy); // dikey ölçek

  // Yatay: her hedef sütun için kaynak sütunu ve iki ağırlık
  final xKaynak = Int32List(yeniEn); // soldaki kaynak sütun
  final xAgirlik = Int32List(yeniEn); // soldaki sütunun ağırlığı (sağdaki = 2048 − bu)
  for (var dx = 0; dx < yeniEn; dx++) {
    var fx = f32((dx + 0.5) * olcekX - 0.5); // kaynaktaki konum (OpenCV float tutar)
    var sx = fx.floor(); // soldaki tam sütun
    fx = f32(fx - sx); // aradaki kesir (0..1)
    if (sx < 0) {
      fx = 0; // görüntünün solundan taşıyorsa ilk sütunu al
      sx = 0;
    }
    if (sx >= kaynak.en - 1) {
      fx = 0; // sağından taşıyorsa son sütunu al
      sx = kaynak.en - 1;
    }
    xKaynak[dx] = sx; // sakla
    xAgirlik[dx] = ((1.0 - fx) * bir).round(); // soldaki ağırlık (saturate_cast<short>)
  }

  // Dikey: aynı hesap satırlar için
  final yKaynak = Int32List(yeniBoy); // üstteki kaynak satır
  final yAgirlik = Int32List(yeniBoy); // üstteki satırın ağırlığı
  for (var dy = 0; dy < yeniBoy; dy++) {
    var fy = f32((dy + 0.5) * olcekY - 0.5); // kaynaktaki konum
    var sy = fy.floor(); // üstteki tam satır
    fy = f32(fy - sy); // kesir
    if (sy < 0) {
      fy = 0; // üstten taşma
      sy = 0;
    }
    if (sy >= kaynak.boy - 1) {
      fy = 0; // alttan taşma
      sy = kaynak.boy - 1;
    }
    yKaynak[dy] = sy; // sakla
    yAgirlik[dy] = ((1.0 - fy) * bir).round(); // üstteki ağırlık
  }

  final hedef = Goruntu.bos(yeniEn, yeniBoy); // sonuç görüntüsü
  final satir0 = Int32List(yeniEn * 3); // üst kaynak satırın yatay karışımı
  final satir1 = Int32List(yeniEn * 3); // alt kaynak satırın yatay karışımı
  void yatayKaristir(int sy, Int32List cikti) {
    final taban = sy * kaynak.en * 3; // kaynak satırın başlangıcı
    for (var dx = 0; dx < yeniEn; dx++) {
      final sx = xKaynak[dx]; // soldaki sütun
      final a0 = xAgirlik[dx], a1 = bir - a0; // iki ağırlık
      final sx1 = sx + 1 < kaynak.en ? sx + 1 : sx; // sağdaki sütun (kenarda kendisi)
      for (var k = 0; k < 3; k++) {
        cikti[dx * 3 + k] = kaynak.rgb[taban + sx * 3 + k] * a0 + kaynak.rgb[taban + sx1 * 3 + k] * a1;
      }
    }
  }

  for (var dy = 0; dy < yeniBoy; dy++) {
    final sy = yKaynak[dy]; // üst satır
    final sy1 = sy + 1 < kaynak.boy ? sy + 1 : sy; // alt satır (kenarda kendisi)
    yatayKaristir(sy, satir0); // üst satırı yatay karıştır
    yatayKaristir(sy1, satir1); // alt satırı yatay karıştır
    final b0 = yAgirlik[dy], b1 = bir - b0; // dikey ağırlıklar
    final taban = dy * yeniEn * 3; // hedef satırın başlangıcı
    for (var i = 0; i < yeniEn * 3; i++) {
      // OpenCV'nin SIMD yuvarlaması: ((b0*(S0>>4))>>16 + (b1*(S1>>4))>>16 + 2) >> 2
      final v = (((b0 * (satir0[i] >> 4)) >> 16) + ((b1 * (satir1[i] >> 4)) >> 16) + 2) >> 2;
      hedef.rgb[taban + i] = _sinirla(v, 0, 255); // 0–255'e sığdır
    }
  }
  return hedef;
}

/// cv2.warpAffine(kaynak, M, (en, boy), INTER_LINEAR, BORDER_REPLICATE) ile aynı hesap.
///
/// [m] ileri yöndeki 2×3 matristir (kaynak → hedef), OpenCV gibi burada tersine çevrilir.
/// Konumlar 1/32 piksel hassasiyetle (INTER_BITS = 5), ağırlıklar 32768'lik tam sayılarla hesaplanır.
Goruntu afinKes(Goruntu kaynak, List<double> m, int en, int boy) {
  // 1) Matrisi ters çevir (cv::invertAffineTransform)
  var d = m[0] * m[4] - m[1] * m[3]; // determinant
  d = d != 0 ? 1.0 / d : 0.0;
  final a11 = m[4] * d, a22 = m[0] * d; // ters matrisin elemanları
  final a12 = -m[1] * d, a21 = -m[3] * d;
  final b1 = -a11 * m[2] - a12 * m[5], b2 = -a21 * m[2] - a22 * m[5];
  final t = [a11, a12, b1, a21, a22, b2]; // hedef → kaynak matrisi

  const abBit = 10, abOlcek = 1 << abBit; // OpenCV: AB_BITS, AB_SCALE
  const araBit = 5, araSayi = 1 << araBit; // INTER_BITS, INTER_TAB_SIZE (32)
  const yuvarlama = abOlcek ~/ araSayi ~/ 2; // round_delta = 16
  final aDelta = Int32List(en), bDelta = Int32List(en); // sütun başına sabit katkılar
  for (var x = 0; x < en; x++) {
    aDelta[x] = (t[0] * x * abOlcek).round(); // saturate_cast<int>(M[0]*x*AB_SCALE)
    bDelta[x] = (t[3] * x * abOlcek).round(); // saturate_cast<int>(M[3]*x*AB_SCALE)
  }

  final hedef = Goruntu.bos(en, boy); // sonuç
  final kEn = kaynak.en, kBoy = kaynak.boy; // kaynak boyutları
  for (var y = 0; y < boy; y++) {
    final x0 = (t[1] * y + t[2]) * abOlcek; // satırın yatay başlangıcı
    final y0 = (t[4] * y + t[5]) * abOlcek; // satırın dikey başlangıcı
    final xb = x0.round() + yuvarlama, yb = y0.round() + yuvarlama; // tam sayıya çevir + yarım adım
    for (var x = 0; x < en; x++) {
      final xx = (xb + aDelta[x]) >> (abBit - araBit); // 1/32 piksel cinsinden kaynak x
      final yy = (yb + bDelta[x]) >> (abBit - araBit); // 1/32 piksel cinsinden kaynak y
      final sx = xx >> araBit, sy = yy >> araBit; // tam piksel
      final ax = (xx & (araSayi - 1)), ay = (yy & (araSayi - 1)); // kesir (0..31)
      // Dört komşunun ağırlıkları (toplamı 32768): (32−ax)(32−ay)*32 ...
      final w00 = (araSayi - ax) * (araSayi - ay) * 32;
      final w01 = ax * (araSayi - ay) * 32;
      final w10 = (araSayi - ax) * ay * 32;
      final w11 = ax * ay * 32;
      // BORDER_REPLICATE: kaynak dışına taşan konum en yakın kenar pikseline sıkıştırılır
      final xa = _sinirla(sx, 0, kEn - 1), xc = _sinirla(sx + 1, 0, kEn - 1);
      final ya = _sinirla(sy, 0, kBoy - 1), yc = _sinirla(sy + 1, 0, kBoy - 1);
      final p00 = (ya * kEn + xa) * 3, p01 = (ya * kEn + xc) * 3; // dört komşunun dizideki yeri
      final p10 = (yc * kEn + xa) * 3, p11 = (yc * kEn + xc) * 3;
      final h = (y * en + x) * 3; // hedef pikselin yeri
      for (var k = 0; k < 3; k++) {
        final v = (kaynak.rgb[p00 + k] * w00 + kaynak.rgb[p01 + k] * w01 + kaynak.rgb[p10 + k] * w10 +
                kaynak.rgb[p11 + k] * w11 + (1 << 14)) >>
            15; // ağırlıklı toplam, yuvarlayıp 32768'e böl
        hedef.rgb[h + k] = _sinirla(v, 0, 255);
      }
    }
  }
  return hedef;
}

/// cv2.getRotationMatrix2D(merkez, açı(derece), 1.0): merkez çevresinde döndürme matrisi.
List<double> donmeMatrisi(double cx, double cy, double aciDerece) {
  final a = aciDerece * math.pi / 180; // dereceyi radyana çevir
  final alfa = math.cos(a), beta = math.sin(a); // ölçek 1
  return [alfa, beta, (1 - alfa) * cx - beta * cy, -beta, alfa, beta * cx + (1 - alfa) * cy];
}

/// Görüntüyü 180° çevirir (cv2.rotate(..., ROTATE_180)).
Goruntu dondur180(Goruntu g) {
  final h = Goruntu.bos(g.en, g.boy); // aynı boyutta boş görüntü
  final n = g.en * g.boy; // piksel sayısı
  for (var i = 0; i < n; i++) {
    final j = n - 1 - i; // karşı köşedeki piksel
    h.rgb[i * 3] = g.rgb[j * 3];
    h.rgb[i * 3 + 1] = g.rgb[j * 3 + 1];
    h.rgb[i * 3 + 2] = g.rgb[j * 3 + 2];
  }
  return h;
}

/// Görüntünün soldan [en] sütununu keser (Python: goruntu[:, :en]).
Goruntu solunuKes(Goruntu g, int en) {
  final h = Goruntu.bos(en, g.boy); // yeni (dar) görüntü
  for (var y = 0; y < g.boy; y++) {
    h.rgb.setRange(y * en * 3, (y + 1) * en * 3, g.rgb, y * g.en * 3); // satırın ilk en pikselini kopyala
  }
  return h;
}

// cv2.cvtColor(BGR2HSV) 8 bit tabloları: bölmeyi tam sayı çarpmaya çevirir (hsv_shift = 12)
const _hsvKaydir = 12;
final Int32List _sBolTablo = Int32List.fromList(
    List.generate(256, (i) => i == 0 ? 0 : ((255 << _hsvKaydir) / i).round())); // doygunluk bölümü
final Int32List _hBolTablo = Int32List.fromList(
    List.generate(256, (i) => i == 0 ? 0 : ((180 << _hsvKaydir) / (6.0 * i)).round())); // ton bölümü (0–180)

/// Tek pikselin OpenCV HSV değeri: ton 0–180, doygunluk 0–255, parlaklık 0–255.
/// Sonuç tek sayıda paketlenir: ton << 16 | doygunluk << 8 | parlaklık.
int hsv(int r, int g, int b) {
  final v = math.max(r, math.max(g, b)); // parlaklık = en büyük kanal
  final vmin = math.min(r, math.min(g, b)); // en küçük kanal
  final fark = v - vmin; // renklilik
  final s = (fark * _sBolTablo[v] + (1 << (_hsvKaydir - 1))) >> _hsvKaydir; // doygunluk
  int h; // ton (bölmeden önce)
  if (v == r) {
    h = g - b; // en parlak kırmızıysa
  } else if (v == g) {
    h = b - r + 2 * fark; // en parlak yeşilse
  } else {
    h = r - g + 4 * fark; // en parlak maviyse
  }
  h = (h * _hBolTablo[fark] + (1 << (_hsvKaydir - 1))) >> _hsvKaydir; // 0–180 ölçeğine getir
  if (h < 0) h += 180; // negatif tonu çevir
  return (h << 16) | (s << 8) | v; // paketle
}

// cv2.cvtColor(BGR2LAB) için sRGB → doğrusal ışık tablosu (0–255 → 0–1)
final Float64List _dogrusalTablo = Float64List.fromList(List.generate(256, (i) {
  final c = i / 255.0; // 0–1
  return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble(); // sRGB gamasını aç
}));

/// Lab'ın f(t) fonksiyonu: küp kök, çok küçük değerlerde doğru parçası.
double _labF(double t) => t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;

/// Tek pikselin OpenCV 8 bit Lab değerinin L ve a* kısmı (cv2.COLOR_BGR2LAB; b* gerekmez).
/// L 0–255 (L*·255/100), a* 0–255 (128 nötr). OpenCV sabit noktalı tablo kullanır; bu kayan noktalı formül
/// ±1 farklı çıkabilir (sınıra etkisi eşdeğerlik sınamasında ölçülür).
/// Sonuç tek sayıda paketlenir: L << 8 | a.
int labLA(int r, int g, int b) {
  final rl = _dogrusalTablo[r], gl = _dogrusalTablo[g], bl = _dogrusalTablo[b]; // doğrusal ışık
  final x = (0.412453 * rl + 0.357580 * gl + 0.180423 * bl) / 0.950456; // X (beyaza göre)
  final y = 0.212671 * rl + 0.715160 * gl + 0.072169 * bl; // Y (parlaklık)
  final fy = _labF(y); // f(Y)
  final l = y > 0.008856 ? 116 * fy - 16 : 903.3 * y; // L* (0–100)
  final a = 500 * (_labF(x) - fy) + 128; // a* (128 nötr)
  final l8 = (l * 255 / 100).round().clamp(0, 255); // 8 bit L
  final a8 = a.round().clamp(0, 255); // 8 bit a*
  return (l8 << 8) | a8; // paketle
}
