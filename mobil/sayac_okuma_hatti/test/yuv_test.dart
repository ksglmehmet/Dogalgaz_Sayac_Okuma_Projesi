// Kamera karesi çevirme testleri: renk, 90° döndürme, hedef şerit ve netlik.

import 'dart:typed_data'; // Uint8List

import 'package:flutter_test/flutter_test.dart'; // test, expect
import 'package:sayac_okuma_hatti/src/hat/yuv.dart'; // KameraKaresi, kareyiCevir, netlik

void main() {
  test('Gri kare griye, 90° döndürmede en ve boy yer değiştirir, sol üst köşe doğru yere gider', () {
    // 4×2 sensör karesi: Y değerleri sırayla 10, 20, ... ; U = V = 128 (renksiz)
    final y = Uint8List.fromList([10, 20, 30, 40, 50, 60, 70, 80]);
    final uv = Uint8List.fromList([128, 128]); // 2×1 renk örneği
    final k = KameraKaresi(4, 2, y, uv, uv, 4, 2, 1, 90);
    final (g, ust, en, boy) = kareyiCevir(k);
    expect((g.en, g.boy, ust, en, boy), (2, 4, 0, 2, 4)); // 90° döndükten sonra en = sensör boyu
    // Saat yönünde 90°: sensörün sol alt pikseli (50) çıktının sol üstüne gelir
    expect(g.rgb[0], 50);
    expect(g.rgb[1], 50); // gri: üç kanal aynı
    // Sensörün sol üst pikseli (10) çıktının sağ üstüne gelir
    expect(g.rgb[(0 * 2 + 1) * 3], 10);
  });

  test('Hedef şerit: yalnızca istenen satırlar çevrilir', () {
    final y = Uint8List.fromList(List.generate(16, (i) => i * 10)); // 4×4, satır satır 0..150
    final uv = Uint8List.fromList(List.filled(4, 128));
    final k = KameraKaresi(4, 4, y, uv, uv, 4, 2, 1, 0, seritUst: 0.5, seritBoy: 0.25); // yalnızca 3. satır
    final (g, ust, _, _) = kareyiCevir(k);
    expect((g.en, g.boy, ust), (4, 1, 2));
    expect(g.rgb[0], 80); // 3. satırın ilk pikseli (2*4+0)*10
  });

  test('Kırmızımsı renk: V yüksek → R büyük', () {
    final k = KameraKaresi(2, 2, Uint8List.fromList([100, 100, 100, 100]), Uint8List.fromList([128]),
        Uint8List.fromList([200]), 2, 1, 1, 0);
    final (g, _, _, _) = kareyiCevir(k);
    expect(g.rgb[0] > g.rgb[1] && g.rgb[0] > g.rgb[2], isTrue);
  });

  test('Netlik: keskin desen düz griden büyük', () {
    final uv = Uint8List.fromList(List.filled(64, 128));
    final duz = KameraKaresi(16, 16, Uint8List.fromList(List.filled(256, 120)), uv, uv, 16, 8, 1, 90);
    final desen = KameraKaresi(16, 16, Uint8List.fromList(List.generate(256, (i) => (i * 97 + 13) % 256)),
        uv, uv, 16, 8, 1, 90); // karışık (keskin) desen
    expect(netlik(duz), 0);
    expect(netlik(desen) > 1000, isTrue);
  });
}
