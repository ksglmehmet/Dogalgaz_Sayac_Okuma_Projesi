// SayacOkuyucu: modelleri yükler ve fotoğraftan ya da canlı kamera karesinden endeksi okur (cihazda, internetsiz).
//
// Hat (sunucudaki v2.7.0 ile aynı sıra):
//   görüntü → YOLO (LiteRT) → tamburu düz kes → kırmızı (ondalık) sınır → kırmızının solu
//   → JPEG 95 → OCR (ONNX Runtime, yalnızca rakam) → endeks
//
// Modeller dosyadan okunur, koda gömülü değildir. YOLO'nun girdi boyu (ör. 640) ve sınıf sayısı model
// dosyasından anlaşılır; yeniden eğitilen bir model aynı biçimde dışa aktarıldıysa kod değişmeden çalışır
// (biçim: doc/MODELLER.md).
// YOLO önce cihazın ekran kartında (GPU) açılmaya çalışılır; olmazsa işlemcide (CPU).
//
// Bütün ağır iş ayrı bir "işçi isolate"ta (arka plan iş parçacığı) yapılır: modeller orada yüklenir ve
// çalışır. Böylece ekran (ve kamera önizlemesi) okuma sürerken donmaz. İşçi istekleri sırayla işler.
// JPEG açma ve JPEG 95 sıkıştırma Android'in kendi kütüphanesiyle yapılır (yerel_kodek.dart).

import 'dart:async'; // Completer: cevabı bekleyen istekler
import 'dart:isolate'; // Isolate, SendPort, ReceivePort: işçiyle haberleşme
import 'dart:typed_data'; // Uint8List, Float32List

import 'package:flutter/services.dart'; // rootBundle, RootIsolateToken, BackgroundIsolateBinaryMessenger
import 'package:onnxruntime/onnxruntime.dart'; // ONNX Runtime (OCR modeli)
import 'package:tflite_flutter/tflite_flutter.dart'; // LiteRT (YOLO modeli)

import 'hat/fotograf.dart'; // png (sonuçta görüntü vermek için)
import 'hat/goruntu.dart'; // Goruntu
import 'hat/ocr.dart'; // ocrGirdisi, ctcCoz
import 'hat/tambur.dart'; // yoloGirdisi, tamburuSec, tamburuKes, kirmiziSinir, kirmizininSolu
import 'hat/yuv.dart'; // KameraKaresi, kareyiCevir
import 'litert_hata.dart'; // LiteRT'nin hata mesajlarını yakalamak
import 'yerel_kodek.dart'; // yerelFotografAc, yerelJpegGidisDonus (Android libjpeg-turbo)

/// [OkumaSonucu.durum] değerleri (sunucudaki v2.7.0 uyarı adlarıyla aynı).
abstract final class OkumaDurumu {
  static const tamam = 'tamam'; // endeks okundu
  static const tamburBulunamadi = 'tambur_bulunamadi'; // YOLO tambur bulamadı (güven < 0,50)
  static const ondalikAlanBulunamadi = 'ondalik_alan_bulunamadi'; // tamburda kırmızı alan bulunamadı
  static const endeksOkunamadi = 'endeks_okunamadi'; // OCR hiç rakam okumadı
  static const dusukOcrGuveni = 'dusuk_ocr_guveni'; // OCR güveni eşiğin altında (varsayılan 0,85)
}

/// Bir okumanın sonucu ve adım süreleri (isolate'ler arasında gönderilebilir düz veri).
class OkumaSonucu {
  /// Okunan rakamlar (G4'te 5, G16'da 6–7 hane); okunamadıysa null.
  String? endeks;

  /// [OkumaDurumu] değerlerinden biri.
  String durum = '';

  /// OCR'ın güveni (0–1): okunan rakamların olasılık ortalaması.
  double ocrGuven = 0;

  /// Tamburun YOLO güveni (0–1).
  double yoloGuven = 0;

  /// Kullanılan YOLO ve yeri (ör. "640, GPU").
  String yoloModeli = '';

  /// Adım adı → milisaniye ("Toplam" dahil).
  final Map<String, int> sureMs = {};

  /// Düz kesilmiş tambur (PNG). Yalnızca `goruntuleriVer: true` ile dolar.
  Uint8List? tamburPng;

  /// OCR'a giden parça, kırmızının solu (PNG). Yalnızca `goruntuleriVer: true` ile dolar.
  Uint8List? kirpintiPng;

  /// Görüntünün (canlı modda bütün dik karenin) boyutu.
  int? fotoEn, fotoBoy;

  /// Tambur kutusunun 4 köşesi, [fotoEn] × [fotoBoy] pikselinde (ekranda çerçeve çizmek için).
  List<List<double>>? kose;
}

/// Okuyucu: işçiyi başlatır, istekleri ona gönderir, cevabı bekler. Uygulama boyunca bir kez yüklenir.
class SayacOkuyucu {
  final SendPort _isci; // işçinin posta kutusu
  final Map<int, Completer<OkumaSonucu>> _bekleyen; // istek no → cevap bekleyen
  final Isolate _isolate; // işçi (kapatmak için)
  int _sira = 0; // sonraki istek numarası

  /// Modellerin yüklenme + ısınma süresi (ms). GPU'da ilk açılış birkaç saniye sürer.
  final int yuklemeMs;

  /// Yükleme bilgisi: YOLO'nun nerede açıldığı (GPU/CPU), girdi boyu, açılamayan denemelerin hataları.
  final String bilgi;

  SayacOkuyucu._(this._isci, this._bekleyen, this._isolate, this.yuklemeMs, this.bilgi);

  /// Modelleri uygulamanın varlıklarından (assets) yükler.
  /// [yoloVarlik], [ocrVarlik]: pubspec.yaml'da `flutter: assets:` altında listelenen dosyalar.
  /// [seritYoloVarlik]: isteğe bağlı ikinci YOLO; yalnızca [kareOku] (canlı şerit) için. Şeride uygun
  /// dikdörtgen girdili model (ör. 640 × 384) verilirse gri dolgu hesaplanmaz, YOLO kısalır. Verilmezse
  /// şerit de [yoloVarlik] ile okunur. İkinci model açılışa kendi GPU hazırlık süresini ekler.
  /// [gpu]: false ise YOLO doğrudan işlemcide açılır.
  /// [ocrEnAzGuven]: OCR güveni bunun altındaysa endeks dönmez ([OkumaDurumu.dusukOcrGuveni]); 0 = kapalı.
  /// 0,85 sunucuyla aynıdır; saha setinde 3 yanlışı engelledi, doğru kaybı olmadı (docs/OLCUMLER.md).
  static Future<SayacOkuyucu> yukle({
    String yoloVarlik = 'assets/modeller/tambur_yolo.tflite',
    String ocrVarlik = 'assets/modeller/rakam_ocr.onnx',
    String? seritYoloVarlik,
    bool gpu = true,
    double ocrEnAzGuven = 0.85,
  }) async {
    Future<Uint8List> oku(String ad) async => (await rootBundle.load(ad)).buffer.asUint8List(); // varlığı oku
    return baytlardanYukle(await oku(yoloVarlik), await oku(ocrVarlik),
        seritYolo: seritYoloVarlik == null ? null : await oku(seritYoloVarlik), gpu: gpu, ocrEnAzGuven: ocrEnAzGuven);
  }

  /// Modelleri bayt olarak verir (ör. sonradan indirilen model dosyaları için).
  static Future<SayacOkuyucu> baytlardanYukle(Uint8List yolo, Uint8List ocr,
      {Uint8List? seritYolo, bool gpu = true, double ocrEnAzGuven = 0.85}) async {
    final gelen = ReceivePort(); // işçiden gelen mesajlar
    final isolate = await Isolate.spawn(_isciBaslat, <Object?>[
      gelen.sendPort,
      RootIsolateToken.instance!, // işçinin Android kanalını (yerel kodek) kullanabilmesi için
      TransferableTypedData.fromList([yolo]), // kopyasız aktarım
      TransferableTypedData.fromList([ocr]),
      gpu,
      seritYolo == null ? null : TransferableTypedData.fromList([seritYolo]), // isteğe bağlı şerit YOLO'su
      ocrEnAzGuven, // OCR güven eşiği
    ]);
    final bekleyen = <int, Completer<OkumaSonucu>>{};
    final hazir = Completer<(SendPort, int, String)>(); // işçinin "hazırım" mesajı
    gelen.listen((m) {
      final liste = m as List;
      if (liste[0] == 'hazir') {
        hazir.complete((liste[1] as SendPort, liste[2] as int, liste[3] as String));
      } else if (liste[0] == 'yuklenemedi') {
        hazir.completeError(StateError(liste[1] as String));
        gelen.close(); // işçi kapandı
      } else {
        final c = bekleyen.remove(liste[0] as int); // bu cevabı bekleyen istek
        if (liste[1] is OkumaSonucu) {
          c?.complete(liste[1] as OkumaSonucu);
        } else {
          c?.completeError(StateError(liste[1].toString())); // işçide hata
        }
      }
    });
    final (port, ms, bilgi) = await hazir.future;
    return SayacOkuyucu._(port, bekleyen, isolate, ms, bilgi);
  }

  Future<OkumaSonucu> _iste(String tur, Object veri, bool goruntuler) {
    final no = _sira++; // istek numarası
    final c = Completer<OkumaSonucu>();
    _bekleyen[no] = c;
    _isci.send([no, tur, veri, goruntuler]); // işçiye gönder
    return c.future;
  }

  /// Fotoğraf baytlarından (JPEG/PNG; EXIF yönü uygulanır) okur.
  /// [goruntuleriVer]: true ise sonuçta tambur ve kırpıntı PNG'leri de olur (birkaç ms ekler).
  Future<OkumaSonucu> fotografOku(Uint8List bayt, {bool goruntuleriVer = false}) =>
      _iste('foto', bayt, goruntuleriVer);

  /// Canlı kamera karesinden okur. Yalnızca karenin hedef şeridi ([KameraKaresi.seritUst],
  /// [KameraKaresi.seritBoy]) okunur; bütün kare için şerit 0–1 bırakılır.
  /// Şerit YOLO'su yüklendiyse o kullanılır; [seritYolo]: false ise fotoğraf YOLO'su (karşılaştırma için).
  Future<OkumaSonucu> kareOku(KameraKaresi kare, {bool goruntuleriVer = false, bool seritYolo = true}) =>
      _iste(seritYolo ? 'kare' : 'kare_foto_yolosu', kare, goruntuleriVer);

  /// İşçiyi ve modelleri kapatır (bellek geri verilir). Sonra bu nesne kullanılmaz.
  void kapat() {
    _isolate.kill(priority: Isolate.immediate); // işçiyi durdur; modellerin belleği onunla gider
    for (final c in _bekleyen.values) {
      c.completeError(StateError('Okuyucu kapatıldı')); // bekleyen istekler boşa düşmesin
    }
    _bekleyen.clear();
  }
}

/// İşçinin giriş noktası (ayrı isolate).
Future<void> _isciBaslat(List<Object?> a) async {
  final ana = a[0] as SendPort; // ana iş parçacığının posta kutusu
  BackgroundIsolateBinaryMessenger.ensureInitialized(a[1] as RootIsolateToken); // Android kanalı bu isolate'te de
  Uint8List bayt(int i) => (a[i] as TransferableTypedData).materialize().asUint8List(); // aktarılan model
  final _Hat hat;
  final sw = Stopwatch()..start();
  try {
    hat = _Hat(bayt(2), bayt(3), a[4] as bool, a[5] == null ? null : bayt(5), a[6] as double);
  } catch (e) {
    ana.send(['yuklenemedi', '$e']);
    return;
  }
  final gelen = ReceivePort(); // isteklerin geleceği posta kutusu
  ana.send(['hazir', gelen.sendPort, sw.elapsedMilliseconds, hat.bilgi]);
  await for (final m in gelen) {
    // istekleri sırayla işle (biri bitmeden diğerine geçme)
    final liste = m as List;
    final no = liste[0] as int, tur = liste[1] as String, veri = liste[2], goruntuler = liste[3] as bool;
    try {
      final OkumaSonucu s;
      if (tur == 'foto') {
        s = await hat.fotograf(veri as Uint8List, goruntuler);
      } else {
        s = await hat.kare(veri as KameraKaresi, goruntuler, seritYolo: tur == 'kare');
      }
      ana.send([no, s]);
    } catch (e) {
      ana.send([no, 'Okuma hatası: $e']);
    }
  }
}

/// YOLO modeli: önce GPU'da, olmazsa CPU'da açılır; GPU çalışırken hata verirse CPU'ya geçer.
/// Girdi eni/boyu ve sınıf sayısı modelden okunur.
class _Yolo {
  final Uint8List _bayt; // model dosyası (CPU'ya geçerken yeniden açmak için)
  late Interpreter _it; // çalıştırıcı
  int en = 0, boy = 0; // girdinin eni ve boyu (modelden; ör. 640 × 640 ya da 640 × 384)
  int satir = 0; // çıktı satır sayısı: 4 kutu + sınıflar + 1 açı
  String nerede = ''; // "GPU" ya da "CPU"
  final List<String> hatalar = []; // açılamayan denemelerin hataları

  _Yolo(this._bayt, {required bool gpu}) {
    if (!(gpu && _ac(gpu: true))) {
      if (!_ac(gpu: false)) throw 'YOLO açılamadı: ${hatalar.join(' | ')}';
    }
  }

  /// Modeli açar, biçimini denetler ve bir kez boş girdiyle çalıştırır (ısınma). Başarılıysa true.
  bool _ac({required bool gpu}) {
    LiteRtHatalari.mesajlar.clear(); // önceki denemenin mesajlarını sil
    final secenek = InterpreterOptions()..threads = 4; // GPU'nun almadığı katmanlar için 4 çekirdek
    try {
      LiteRtHatalari.bagla(secenek); // LiteRT'nin hata mesajlarını yakala
    } catch (_) {}
    var asama = 'açma';
    try {
      if (gpu) {
        secenek.addDelegate(GpuDelegateV2(
            options: GpuDelegateOptionsV2(
          isPrecisionLossAllowed: true, // GPU 16 bit hesap yapabilir (hızlı); kutu için yeterli
          inferencePriority1: 2, // TFLITE_GPU_INFERENCE_PRIORITY_MIN_LATENCY: en kısa süre
        )));
      }
      _it = Interpreter.fromBuffer(_bayt, options: secenek); // aç + bellek ayır
      asama = 'biçim';
      final g = _it.getInputTensor(0).shape, c = _it.getOutputTensor(0).shape; // girdi ve çıktı şekli
      if (g.length != 4 || g[0] != 1 || g[1] != 3) {
        throw 'girdi [1, 3, boy, en] olmalı, model: $g (doc/MODELLER.md)';
      }
      if (c.length != 3 || c[0] != 1 || c[1] < 6) throw 'çıktı [1, 4+sınıf+1, N] olmalı, model: $c';
      boy = g[2];
      en = g[3];
      satir = c[1];
      asama = 'ilk çalıştırma';
      calistir(Float32List(3 * en * boy)); // ısınma
      nerede = gpu ? 'GPU' : 'CPU';
      return true;
    } catch (e) {
      hatalar.add('YOLO ${gpu ? 'GPU' : 'CPU'} ($asama): $e; LiteRT: ${LiteRtHatalari.mesajlar.join(' | ')}');
      return false;
    }
  }

  /// Çalıştırır; ham çıktı [satir × N] düz dizi ve N döner.
  (Float32List, int) calistir(Float32List girdi) {
    _it.getInputTensor(0).data = girdi.buffer.asUint8List(); // girdiyi kopyala
    _it.invoke(); // çalıştır
    final t = _it.getOutputTensor(0); // çıktı tensörü [1, satir, N]
    final bayt = t.data; // ham baytlar
    final cikti = Float32List.fromList(bayt.buffer.asFloat32List(bayt.offsetInBytes, bayt.lengthInBytes ~/ 4));
    return (cikti, t.shape[2]);
  }

  /// Çalıştırır; GPU'da hata olursa CPU'da yeniden açıp bir kez daha dener.
  (Float32List, int) guvenliCalistir(Float32List girdi) {
    try {
      return calistir(girdi);
    } catch (e) {
      if (nerede != 'GPU') rethrow; // CPU'da hata: yapacak bir şey yok
      hatalar.add('YOLO GPU çalışırken: $e; CPU\'ya geçildi');
      if (!_ac(gpu: false)) rethrow;
      return calistir(girdi);
    }
  }

  /// Ör. "640, GPU" (kare girdi) ya da "640×384, GPU" (dikdörtgen girdi).
  String get aciklama => '${en == boy ? '$en' : '$en×$boy'}, $nerede';
}

/// Modelleri tutan ve hattı çalıştıran sınıf (yalnızca işçide yaşar).
class _Hat {
  late final _Yolo _yolo; // tambur bulucu (fotoğraf; şerit YOLO'su yoksa şerit de)
  _Yolo? _seritYolo; // isteğe bağlı: canlı şerit için dikdörtgen girdili YOLO
  late final OrtSession _ocr; // OCR oturumu
  final double _ocrEnAzGuven; // OCR güven eşiği (0 = kapalı)
  String bilgi = ''; // yükleme bilgisi

  _Hat(Uint8List yoloBayt, Uint8List ocrBayt, bool gpu, Uint8List? seritBayt, this._ocrEnAzGuven) {
    final sw = Stopwatch()..start();
    _yolo = _Yolo(yoloBayt, gpu: gpu);
    final msYolo = sw.elapsedMilliseconds; // GPU'nun modeli hazırlaması dahil
    if (seritBayt != null) _seritYolo = _Yolo(seritBayt, gpu: gpu); // ikinci model (kendi hazırlık süresi)
    final msSerit = sw.elapsedMilliseconds - msYolo; // şerit YOLO'sunun hazırlık süresi
    try {
      OrtEnv.instance.init(); // ONNX Runtime ortamı
      final secenek = OrtSessionOptions()..setIntraOpNumThreads(4); // 4 çekirdek
      _ocr = OrtSession.fromBuffer(ocrBayt, secenek); // OCR oturumu
      final (_, sinif) = _ocrCalistir(OcrGirdisi(Float32List(3 * ocrBoy * 160), 160)); // ısınma + biçim
      if (sinif != 11) throw 'çıktı [1, adım, 11] olmalı (boş + 10 rakam), model: $sinif sınıf (doc/MODELLER.md)';
    } catch (e) {
      throw 'OCR (ONNX Runtime) açılamadı: $e';
    }
    final s = _seritYolo;
    bilgi = [
      'YOLO ${_yolo.aciklama} ($msYolo ms, ${_yolo.satir - 5} sınıf)'
          '${s != null ? ' · şerit YOLO ${s.aciklama} ($msSerit ms)' : ''}'
          ' · OCR (${sw.elapsedMilliseconds - msYolo - msSerit} ms)',
      ..._yolo.hatalar,
      ...?s?.hatalar,
    ].join('\n');
  }

  /// OCR'ı çalıştırır; [adım × 11] olasılık düz dizisi ve sınıf sayısı döner.
  (Float32List, int) _ocrCalistir(OcrGirdisi g) {
    final tensor = OrtValueTensor.createTensorWithDataList(g.tensor, [1, 3, ocrBoy, g.en]); // girdi
    final secenek = OrtRunOptions(); // çalıştırma seçenekleri
    final ciktilar = _ocr.run(secenek, {_ocr.inputNames.first: tensor}); // çalıştır (girdi adı modelden)
    final adimlar = (ciktilar[0]!.value as List)[0] as List; // [1][adım][sınıf] → ilk örnek
    final sinif = adimlar.isEmpty ? 0 : (adimlar[0] as List).length; // sınıf sayısı
    final duz = Float32List(adimlar.length * sinif); // düz diziye çevir
    for (var t = 0; t < adimlar.length; t++) {
      final satir = adimlar[t] as List;
      for (var c = 0; c < sinif; c++) {
        duz[t * sinif + c] = (satir[c] as num).toDouble();
      }
    }
    tensor.release(); // yerel belleği bırak
    secenek.release();
    for (final c in ciktilar) {
      c?.release();
    }
    return (duz, sinif);
  }

  /// Fotoğraf: Android'de aç (EXIF yönü), sonra hattı çalıştır.
  Future<OkumaSonucu> fotograf(Uint8List bayt, bool goruntuler) async {
    final s = OkumaSonucu();
    final toplam = Stopwatch()..start();
    final foto = await yerelFotografAc(bayt);
    s.sureMs['Fotoğrafı açma'] = toplam.elapsedMilliseconds;
    s.fotoEn = foto.en;
    s.fotoBoy = foto.boy;
    return _calistir(_yolo, foto, s, toplam, 0, goruntuler);
  }

  /// Canlı kare: yalnızca hedef şerit RGB'ye çevrilir (+ döndürme) ve okunur.
  Future<OkumaSonucu> kare(KameraKaresi k, bool goruntuler, {bool seritYolo = true}) async {
    final s = OkumaSonucu();
    final toplam = Stopwatch()..start();
    final (serit, ust, kareEn, kareBoy) = kareyiCevir(k); // şerit ve şeridin karedeki üst kenarı
    s.sureMs['Kareyi çevirme (şerit)'] = toplam.elapsedMilliseconds;
    s.fotoEn = kareEn; // çerçeve bütün kareye göre çizilir
    s.fotoBoy = kareBoy;
    final yolo = seritYolo ? (_seritYolo ?? _yolo) : _yolo; // şerit modeli varsa ve istenmişse o
    return _calistir(yolo, serit, s, toplam, ust, goruntuler);
  }

  /// Ortak hat: YOLO → kesme → kırmızı sınır → JPEG 95 → OCR. [yolo]: kullanılacak model (fotoğraf ya da şerit).
  /// [ustKaydir]: köşeleri bütün kareye taşımak için.
  Future<OkumaSonucu> _calistir(
      _Yolo yolo, Goruntu foto, OkumaSonucu s, Stopwatch toplam, int ustKaydir, bool goruntuler) async {
    // 1) YOLO
    var sw = Stopwatch()..start();
    final girdi = yoloGirdisi(foto, yolo.en, yolo.boy); // letterbox (modelin girdi eni ve boyu)
    s.sureMs['YOLO girdisi'] = sw.elapsedMilliseconds;
    sw = Stopwatch()..start();
    final (cikti, n) = yolo.guvenliCalistir(girdi.tensor);
    final kutu = tamburuSec(cikti, n, girdi, satir: yolo.satir); // en güvenli tambur (güven ≥ 0,50)
    s.yoloModeli = yolo.aciklama;
    s.sureMs['YOLO (${yolo.aciklama})'] = sw.elapsedMilliseconds;
    if (kutu == null) {
      s.durum = OkumaDurumu.tamburBulunamadi;
      s.sureMs['Toplam'] = toplam.elapsedMilliseconds;
      return s;
    }
    s.yoloGuven = kutu.guven;
    s.kose = [for (final k in kutu.koseler()) [k[0], k[1] + ustKaydir]]; // bütün kare koordinatına taşı

    // 2) Tamburu kes, kırmızı sınırı bul
    sw = Stopwatch()..start();
    final kesit = tamburuKes(foto, kutu); // düz tambur
    final sinir = kirmiziSinir(kesit); // kırmızı sınır
    if (goruntuler) s.tamburPng = png(kesit);
    s.sureMs['Kesme + kırmızı sınır'] = sw.elapsedMilliseconds;
    if (sinir == null) {
      s.durum = OkumaDurumu.ondalikAlanBulunamadi; // sunucuda bu durumda OCR yapılmaz
      s.sureMs['Toplam'] = toplam.elapsedMilliseconds;
      return s;
    }

    // 3) Kırmızının solunu JPEG 95'ten geçir (sunucu gibi; OCR bu izle eğitildi) ve OCR girdisini hazırla
    sw = Stopwatch()..start();
    final sol = await yerelJpegGidisDonus(kirmizininSolu(kesit, sinir));
    if (goruntuler) s.kirpintiPng = png(sol);
    final ocrG = ocrGirdisi(sol);
    s.sureMs['JPEG 95 + OCR girdisi'] = sw.elapsedMilliseconds;

    // 4) OCR
    sw = Stopwatch()..start();
    final (olasilik, sinif) = _ocrCalistir(ocrG);
    final o = ctcCoz(olasilik, sinif == 0 ? 0 : olasilik.length ~/ sinif); // yalnızca rakam çözme
    s.sureMs['OCR (rakam okuma)'] = sw.elapsedMilliseconds;
    s.ocrGuven = o.guven;
    if (o.metin.isEmpty) {
      s.durum = OkumaDurumu.endeksOkunamadi;
    } else if (o.guven < _ocrEnAzGuven) {
      s.durum = OkumaDurumu.dusukOcrGuveni; // belirsiz okuma: endeks dönmez (sunucuyla aynı kural)
    } else {
      s.endeks = o.metin; // endeks = okunan bütün rakamlar (v2.7.0 kuralı)
      s.durum = OkumaDurumu.tamam;
    }
    s.sureMs['Toplam'] = toplam.elapsedMilliseconds;
    return s;
  }
}
