// Android'in kendi JPEG kütüphanesini (libjpeg-turbo) kullanan fotoğraf açma ve JPEG 95 gidiş-dönüş.
// Karşı tarafı: android/src/main/kotlin/.../Kodek.kt ("sayac_okuma_hatti/kodek" kanalı; titreşim de burada).
// Neden: sunucudaki Python hattı da libjpeg-turbo kullanıyor; saf Dart JPEG sıkıştırıcısı ölçümde
// 834 fotoğrafta 5 okumayı bozdu (araclar/esdeger/karsilastir.py). Bilgisayardaki sınama
// aracı (tool/esdeger.dart) ise saf Dart sürümünü (lib/src/hat/fotograf.dart) kullanır.

import 'dart:isolate'; // Isolate.run: kare çevirmeyi arka planda yapmak

import 'package:flutter/services.dart'; // MethodChannel: Android koduyla konuşmak

import 'hat/goruntu.dart'; // Goruntu
import 'hat/yuv.dart'; // KameraKaresi, kareyiCevir

const _kanal = MethodChannel('sayac_okuma_hatti/kodek'); // Android'deki kanalla aynı ad

/// Haritadan (en, boy, rgb) Goruntu üretir.
Goruntu _goruntu(Map cevap) => Goruntu(cevap['en'] as int, cevap['boy'] as int, cevap['rgb'] as Uint8List);

/// Fotoğraf baytlarını Android'de açar; EXIF yönünü uygular.
Future<Goruntu> yerelFotografAc(Uint8List bayt) async =>
    _goruntu((await _kanal.invokeMethod<Map>('fotografAc', {'bayt': bayt}))!);

/// Telefonu titretir (Android'in titreşim servisiyle). Flutter'ın HapticFeedback'i telefonun "dokunsal geri
/// bildirim" ayarına bağlı; denenen bir telefonda (Redmi Note 10S) titretmedi. Hata olursa sessizce geçer.
/// Okuma hattının parçası değildir; ekranda kullanmak isteyenler için kolaylık.
Future<void> titret([int ms = 200]) async {
  try {
    await _kanal.invokeMethod('titret', {'ms': ms});
  } catch (_) {} // titreşim yoksa okuma yine de sürsün
}

/// Pilin anlık durumu (enerji ölçümü için).
class PilDurumu {
  /// Pilden çekilen anlık akım (mA, pozitif). Şarj kablosu takılıyken anlamsızdır.
  final double akimMa;

  /// Pil gerilimi (mV).
  final int gerilimMv;

  /// Doluluk (%).
  final int yuzde;

  /// Şarj kablosu takılı mı (takılıyken ölçüm yapılmamalı).
  final bool sarjda;

  const PilDurumu(this.akimMa, this.gerilimMv, this.yuzde, this.sarjda);

  /// Anlık güç (mW).
  double get gucMw => akimMa * gerilimMv / 1000;
}

/// Pilin anlık durumunu okur (Android BatteryManager). Okunamazsa null.
/// Android akımı µA ister ama bazı üreticiler mA verir; işaret de üreticiye göre değişir. Telefon çalışırken
/// akım yüzlerce mA olduğundan |değer| ≥ 10 000 ise µA sayılıp 1000'e bölünür, değilse mA sayılır.
Future<PilDurumu?> pilDurumu() async {
  try {
    final m = (await _kanal.invokeMethod<Map>('pil'))!;
    final ham = (m['akim'] as int).abs(); // ham akım (işaretsiz)
    final ma = ham >= 10000 ? ham / 1000.0 : ham.toDouble(); // µA → mA (gerekirse)
    return PilDurumu(ma, m['gerilim'] as int, m['yuzde'] as int, m['sarjda'] as bool);
  } catch (_) {
    return null; // desteklenmiyor ya da hata
  }
}

/// Kırpıntıyı Android'in kodlayıcısıyla JPEG 95 yapıp geri açar (sunucunun JPEG'i gibi).
Future<Goruntu> yerelJpegGidisDonus(Goruntu g) async =>
    _goruntu((await _kanal.invokeMethod<Map>('jpegGidisDonus', {'rgb': g.rgb, 'en': g.en, 'boy': g.boy}))!);

/// Canlı kamera karesinin TAMAMINI (şerit değil) dik telefona göre döndürüp JPEG yapar.
/// Okuma hattının parçası değildir: kareyi saklamak (ör. eğitim verisi toplamak) için kolaylık.
/// [OkumaSonucu.kose] bu JPEG'in pikselindedir (aynı dik kare). YUV → RGB çevirmesi arka plandaki bir
/// isolate'te yapılır (~1280×720 karede onlarca ms), JPEG'i Android'in kodlayıcısı yapar.
Future<Uint8List> kareyiJpegYap(KameraKaresi k, {int kalite = 95}) async {
  // Aynı kare, şerit yerine bütün dik kareyi kapsayacak biçimde (seritUst 0, seritBoy 1: varsayılan)
  final tam = KameraKaresi(k.en, k.boy, k.y, k.u, k.v, k.ySatir, k.uvSatir, k.uvPiksel, k.donme);
  final g = await Isolate.run(() => kareyiCevir(tam).$1); // RGB'ye çevir (ekranı dondurmadan)
  return (await _kanal.invokeMethod<Uint8List>(
      'jpegKodla', {'rgb': g.rgb, 'en': g.en, 'boy': g.boy, 'kalite': kalite}))!;
}
