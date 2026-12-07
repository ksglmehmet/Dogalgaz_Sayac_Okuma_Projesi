// YOLO çıktısı çözme testleri: iki sınıflı (obb_v2: tambur, barkod) ve tek sınıflı (yeniden eğitilecek model)
// çıktıdan aynı kutu çıkmalı; güven 0,50'nin altındaysa tambur yok sayılmalı.

import 'dart:typed_data'; // Float32List

import 'package:flutter_test/flutter_test.dart'; // test, expect
import 'package:sayac_okuma_hatti/src/hat/goruntu.dart'; // Goruntu
import 'package:sayac_okuma_hatti/src/hat/tambur.dart'; // YoloGirdisi, yoloGirdisi, tamburuSec

/// N = 2 adaylı sahte YOLO çıktısı üretir. [siniflar]: her adayın sınıf güvenleri (sınıf 0 = tambur).
Float32List cikti(List<List<double>> siniflar) {
  final satir = 4 + siniflar[0].length + 1; // kutu + sınıflar + açı
  final c = Float32List(satir * 2); // [satir × N] düz dizi
  const kutular = [
    [0.5, 0.5, 0.25, 0.125, 0.3], // aday 0: merkez, en, boy (0–1), açı
    [0.1, 0.1, 0.05, 0.05, 0.0], // aday 1
  ];
  for (var i = 0; i < 2; i++) {
    for (var r = 0; r < 4; r++) {
      c[r * 2 + i] = kutular[i][r]; // x, y, w, h
    }
    for (var s = 0; s < siniflar[i].length; s++) {
      c[(4 + s) * 2 + i] = siniflar[i][s]; // sınıf güvenleri
    }
    c[(satir - 1) * 2 + i] = kutular[i][4]; // açı en son satırda
  }
  return c;
}

void main() {
  final girdi = YoloGirdisi(Float32List(0), 0.5, 0, 0, 640, 640); // fotoğraf 1280 px → girdi 640 (oran 0,5)

  test('İki sınıflı çıktı (7 satır): en güvenli tambur seçilir, fotoğraf pikseline çevrilir', () {
    final k = tamburuSec(cikti([[0.9, 0.1], [0.6, 0.95]]), 2, girdi, satir: 7)!; // aday 1'in barkodu yüksek
    expect((k.cx, k.cy, k.en, k.boy), (640.0, 640.0, 320.0, 160.0)); // 0,5 × 640 / 0,5 = 640 ...
    expect(k.aci, closeTo(0.3, 1e-6));
    expect(k.guven, closeTo(0.9, 1e-6));
  });

  test('Tek sınıflı çıktı (6 satır): aynı kutu ve açı', () {
    final k = tamburuSec(cikti([[0.9], [0.6]]), 2, girdi, satir: 6)!;
    expect((k.cx, k.cy, k.en, k.boy), (640.0, 640.0, 320.0, 160.0));
    expect(k.aci, closeTo(0.3, 1e-6)); // açı son satırdan okunur
  });

  test('Güven 0,50 altında: tambur yok', () {
    expect(tamburuSec(cikti([[0.4], [0.3]]), 2, girdi, satir: 6), isNull);
  });

  test('Dikdörtgen girdi (640 × 384): şerit dolgusuz sığar, dolgu yalnızca üst ve altta', () {
    final g = yoloGirdisi(Goruntu.bos(1280, 720), 640, 384); // 1280×720 şerit → oran 0,5 → 640×360
    expect((g.en, g.boy, g.oran, g.sol, g.ust), (640, 384, 0.5, 0, 12)); // (384 − 360) / 2 = 12 satır dolgu
    expect(g.tensor.length, 3 * 640 * 384);
    expect(g.tensor[0], closeTo(114 / 255, 1e-6)); // sol üst: gri dolgu
    expect(g.tensor[12 * 640], closeTo(0, 1e-6)); // 13. satır: görüntü (siyah)
  });

  test('Dikdörtgen girdi: x ve en girdinin enine, y ve boy boyuna göre çözülür', () {
    final dik = YoloGirdisi(Float32List(0), 0.5, 0, 12, 640, 384); // yukarıdaki şerit
    final k = tamburuSec(cikti([[0.9], [0.6]]), 2, dik, satir: 6)!;
    // cx = 0,5 × 640 / 0,5 = 640; cy = (0,5 × 384 − 12) / 0,5 = 360; en = 0,25 × 640 / 0,5; boy = 0,125 × 384 / 0,5
    expect((k.cx, k.cy, k.en, k.boy), (640.0, 360.0, 320.0, 96.0));
  });
}
