// Saf Dart hat fonksiyonlarının küçük testleri (flutter test).

import 'dart:typed_data'; // Float32List

import 'package:flutter_test/flutter_test.dart'; // test, expect
import 'package:sayac_okuma_hatti/src/hat/goruntu.dart'; // hsv, boyutlandir, Goruntu
import 'package:sayac_okuma_hatti/src/hat/ocr.dart'; // ctcCoz

void main() {
  test('HSV: OpenCV ile aynı değerler', () {
    // OpenCV: BGR (0,0,255) saf kırmızı → H 0, S 255, V 255; (255,0,0) mavi → H 120
    expect(hsv(255, 0, 0), (0 << 16) | (255 << 8) | 255); // kırmızı
    expect(hsv(0, 0, 255) >> 16, 120); // mavi
    expect(hsv(0, 255, 0) >> 16, 60); // yeşil
    expect(hsv(128, 128, 128), 128); // gri: ton 0, doygunluk 0, parlaklık 128
  });

  test('CTC: boş ve tekrarlar atılır, araya boş girince tekrar eden rakam kalır', () {
    // Adımlar: '0', '0', boş, '0', '7' → "007"
    final siniflar = [1, 1, 0, 1, 8];
    final p = Float32List(siniflar.length * 11);
    for (var t = 0; t < siniflar.length; t++) {
      p[t * 11 + siniflar[t]] = 0.9; // seçilen sınıfa yüksek olasılık
    }
    final s = ctcCoz(p, siniflar.length);
    expect(s.metin, '007');
    expect(s.guven, closeTo(0.9, 1e-6));
  });

  test('Boyutlandırma: aynı boyutta görüntü değişmez, 2 kat küçültme ortalar', () {
    final g = Goruntu(2, 2, Uint8List.fromList([0, 0, 0, 100, 100, 100, 100, 100, 100, 200, 200, 200]));
    expect(identical(boyutlandir(g, 2, 2), g), isTrue);
    expect(boyutlandir(g, 1, 1).rgb[0], 100); // (0+100+100+200)/4
  });
}
