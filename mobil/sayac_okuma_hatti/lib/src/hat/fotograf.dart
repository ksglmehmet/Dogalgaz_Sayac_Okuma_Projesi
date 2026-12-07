// Fotoğrafı açmak (EXIF yönüyle) ve kırpıntıyı JPEG'e çevirip geri açmak. Saf Dart ("image" paketi).

import 'dart:typed_data'; // Uint8List

import 'package:image/image.dart' as img; // saf Dart görüntü kütüphanesi (JPEG/PNG okuma-yazma)

import 'goruntu.dart'; // Goruntu

/// JPEG/PNG baytlarını açar, telefonun yön bilgisini (EXIF) uygular, RGB görüntü döner.
/// Python karşılığı: sunucu/sayac_okuma/tambur.py fotograf_ac() (PIL + exif_transpose).
Goruntu fotografAc(Uint8List bayt) {
  final g = img.decodeImage(bayt); // dosyayı çöz
  if (g == null) throw const FormatException('Fotoğraf açılamadı'); // bozuk dosya
  final d = img.bakeOrientation(g); // "yan çektim" bilgisi varsa pikselleri gerçekten döndür
  final rgb = Uint8List.fromList(d.getBytes(order: img.ChannelOrder.rgb)); // RGB baytları (kopya)
  return Goruntu(d.width, d.height, rgb);
}

/// Görüntüyü PNG baytlarına çevirir (kayıt ve karşılaştırma için; kayıpsız).
Uint8List png(Goruntu g) {
  final im = img.Image.fromBytes(width: g.en, height: g.boy, bytes: g.rgb.buffer, numChannels: 3);
  return img.encodePng(im);
}

/// Kırpıntıyı JPEG (kalite 95) yapıp geri açar.
/// Sunucu kırpıntıyı OCR'a JPEG 95 olarak gönderiyor ve OCR modeli de bu JPEG kırpıntılarla eğitildi;
/// telefonda da aynı sıkıştırma izini taşısın diye. Python karşılığı: sunucu/sayac_okuma/tambur.py jpeg().
Goruntu jpegGidisDonus(Goruntu g) => fotografAc(jpeg95(g)); // sıkıştır, geri aç

/// Görüntüyü JPEG (kalite 95, 4:2:0 renk örnekleme; OpenCV'nin varsayılanı) baytlarına çevirir.
Uint8List jpeg95(Goruntu g) {
  final im = img.Image.fromBytes(width: g.en, height: g.boy, bytes: g.rgb.buffer, numChannels: 3);
  return img.encodeJpg(im, quality: 95, chroma: img.JpegChroma.yuv420);
}
