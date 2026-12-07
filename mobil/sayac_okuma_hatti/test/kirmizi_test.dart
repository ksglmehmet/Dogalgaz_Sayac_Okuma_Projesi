// Kırmızı sınır testleri: Lab çevirmesi OpenCV'ye yakın mı; göreli yöntem soluk / mavi tonlu kırmızıyı buluyor mu;
// mutlak yöntem (v2.7.0) eskisi gibi çalışıyor mu. Sunucudaki tests/test_yolo_hat.py ile aynı çizimler.

import 'package:flutter_test/flutter_test.dart'; // test, expect
import 'package:sayac_okuma_hatti/src/hat/goruntu.dart'; // Goruntu, labLA
import 'package:sayac_okuma_hatti/src/hat/tambur.dart'; // kirmiziSinir, kirmiziSinirMutlak, kirmiziSinirGoreli

/// 400 × 50 tambur çizer (RGB). [zemin]: rakam alanı, [hane]: 5 hane çizgisi, [kirmizi]: 320–400 arası
/// (null ise kırmızı yok). [ters]: kırmızı solda (0–80), haneler sağda.
Goruntu tamburCiz(List<int> zemin, List<int> hane, List<int>? kirmizi, {bool ters = false}) {
  final g = Goruntu.bos(400, 50); // boş tambur
  void boya(int x0, int x1, int y0, int y1, List<int> renk) {
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final xx = ters ? 399 - x : x; // ters ise yatay ayna
        final p = (y * 400 + xx) * 3; // pikselin yeri
        g.rgb[p] = renk[0];
        g.rgb[p + 1] = renk[1];
        g.rgb[p + 2] = renk[2];
      }
    }
  }

  boya(0, 400, 0, 50, zemin); // zemin
  for (var i = 0; i < 5; i++) {
    boya(20 + i * 60, 30 + i * 60, 10, 40, hane); // hane çizgileri
  }
  if (kirmizi != null) boya(320, 400, 0, 50, kirmizi); // ondalık alan
  return g;
}

// Sunucu testindeki renkler (BGR → RGB çevrildi)
const maviZemin = [150, 170, 175]; // mavi tonlu beyaz
const koyuHane = [45, 55, 60]; // koyu rakam
const solukKirmizi = [170, 150, 165]; // HSV doygunluğu ~30 (< 40): mutlak yöntem bulamaz

void main() {
  test('Lab L ve a*: OpenCV 8 bit değerlerinden en çok 1 farklı', () {
    // (r, g, b, OpenCV L, OpenCV a*): cv2.cvtColor(BGR2LAB) ile üretildi
    const ornekler = [
      (150, 170, 175, 174, 122),
      (170, 150, 165, 164, 138),
      (200, 30, 30, 110, 191),
      (0, 0, 0, 0, 128),
      (255, 255, 255, 255, 128),
      (45, 55, 60, 57, 125),
      (99, 98, 81, 105, 125),
      (10, 20, 30, 15, 128),
    ];
    for (final (r, g, b, l, a) in ornekler) {
      final la = labLA(r, g, b); // paketli L ve a*
      expect(((la >> 8) - l).abs(), lessThanOrEqualTo(1), reason: 'L ($r, $g, $b)');
      expect(((la & 255) - a).abs(), lessThanOrEqualTo(1), reason: 'a* ($r, $g, $b)');
    }
  });

  test('Göreli: mavi tonlu soluk kırmızıyı bulur, mutlak bulamaz', () {
    final t = tamburCiz(maviZemin, koyuHane, solukKirmizi);
    expect(kirmiziSinirMutlak(t), isNull); // HSV eşiği bulamıyor
    final s = kirmiziSinir(t)!; // karma: göreli buluyor
    expect(s.tur, 'göreli');
    expect(s.ters, isFalse);
    expect((s.x - 320).abs(), lessThanOrEqualTo(6));
  });

  test('Göreli: kırmızı solda ise ters', () {
    final s = kirmiziSinir(tamburCiz(maviZemin, koyuHane, solukKirmizi, ters: true))!;
    expect(s.tur, 'göreli');
    expect(s.ters, isTrue);
  });

  test('Kırmızı yoksa null', () {
    expect(kirmiziSinir(tamburCiz(maviZemin, koyuHane, null)), isNull);
  });

  test('Canlı kırmızı siyah tamburda: göreli bulamaz, mutlak (canlı) bulur', () {
    // Sunucu testindeki sayac_resmi(): siyah tambur, beyaz haneler, canlı kırmızı (BGR 30,30,200)
    final s = kirmiziSinir(tamburCiz([20, 20, 20], [240, 240, 240], [200, 30, 30]))!;
    expect(s.tur, 'canlı');
    expect((s.x - 320).abs(), lessThanOrEqualTo(6));
  });
}
