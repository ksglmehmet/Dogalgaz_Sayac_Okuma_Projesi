// Eşdeğerlik sınaması, 2. adım: Dart hattı, sunucu hattıyla (Python) aynı kırpıntıyı üretiyor mu?
//
// araclar/esdeger/hazirla.py'nin yazdığı referans.csv'deki YOLO kutularını alır, telefondaki kodla
// (lib/src/hat/) fotoğrafı açar, tamburu keser, kırmızı sınırı bulur; sonuçları dart.csv'ye, kırpıntıları
// PNG'ye yazar (dart/: JPEG'den önce, dart_jpeg/: Dart'ın JPEG 95 gidiş-dönüşünden sonra).
// Fotoğraf yolları referans.csv'de mutlak yazılıdır; iki adım aynı makinede (ya da aynı bağlamalarla) çalışmalı.
// Telefonda JPEG işini Android'in kodlayıcısı yapar; burada saf Dart sürümü (lib/src/hat/fotograf.dart) kullanılır.
//
// Çalıştırma (bu paketin klasöründe):  dart run tool/esdeger.dart <hazirla.py'nin çıktı klasörü>
// Sonra: python araclar/esdeger/karsilastir.py <aynı klasör>

import 'dart:io'; // dosya okuma/yazma

import 'package:sayac_okuma_hatti/src/hat/fotograf.dart'; // fotografAc, png, jpegGidisDonus
import 'package:sayac_okuma_hatti/src/hat/tambur.dart'; // TamburKutusu, tamburuKes, kirmiziSinir ...

void main(List<String> argumanlar) {
  if (argumanlar.isEmpty) {
    stderr.writeln('Kullanım: dart run tool/esdeger.dart <klasör> (referans.csv\'nin olduğu klasör)');
    exit(2);
  }
  final kok = argumanlar.first; // referans klasörü
  final dartKlasor = Directory('$kok/dart')..createSync(); // JPEG'den önceki kırpıntılar
  final jpegKlasor = Directory('$kok/dart_jpeg')..createSync(); // JPEG gidiş-dönüşten sonra
  final satirlar = File('$kok/referans.csv').readAsLinesSync(); // referans satırları
  final baslik = satirlar.first.split(';'); // sütun adları
  final cikti = StringBuffer('no;tambur_en;tambur_boy;sinir_x;ters;tur;sol_en;ms\n'); // dart.csv
  var sayac = 0; // işlenen fotoğraf
  for (final satir in satirlar.skip(1)) {
    final d = Map.fromIterables(baslik, satir.split(';')); // sütun adı → değer
    if (d['cx']!.isEmpty) continue; // Python tambur bulamadıysa atla
    final sw = Stopwatch()..start(); // süre ölçümü
    final foto = fotografAc(File(d['yol']!).readAsBytesSync()); // fotoğrafı aç (EXIF)
    final kutu = TamburKutusu(double.parse(d['cx']!), double.parse(d['cy']!), double.parse(d['w']!),
        double.parse(d['h']!), double.parse(d['aci']!), double.parse(d['guven']!)); // Python'un bulduğu kutu
    final kesit = tamburuKes(foto, kutu); // düz tambur
    final sinir = kirmiziSinir(kesit); // kırmızı sınır
    var sonuc = '${d['no']};${kesit.en};${kesit.boy};;;;'; // sınır yoksa boş sütunlar
    if (sinir != null) {
      final sol = kirmizininSolu(kesit, sinir); // OCR'a gidecek parça
      File('${dartKlasor.path}/${d['no']}.png').writeAsBytesSync(png(sol)); // JPEG'den önce
      File('${jpegKlasor.path}/${d['no']}.png').writeAsBytesSync(png(jpegGidisDonus(sol))); // JPEG 95'ten sonra
      sonuc = '${d['no']};${kesit.en};${kesit.boy};${sinir.x};${sinir.ters ? 'True' : 'False'};${sinir.tur};${sol.en}';
    }
    sw.stop();
    cikti.write('$sonuc;${sw.elapsedMilliseconds}\n'); // satırı ekle
    sayac++;
    if (sayac % 100 == 0) stdout.writeln('  $sayac');
  }
  File('$kok/dart.csv').writeAsStringSync(cikti.toString()); // sonuçları yaz
  stdout.writeln('yazıldı: $kok/dart.csv ($sayac fotoğraf)');
}
