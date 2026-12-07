// Tambur işleri: YOLO girdisini hazırlamak, YOLO çıktısından tamburu seçmek, tamburu düz kesmek ve
// kırmızı (ondalık) sınırı bulmak. Python karşılığı (sunucu/sayac_okuma/tambur.py) ile satır satır aynıdır.
// Saf Dart'tır; model çalıştırmaz (model çalıştırma lib/src/okuyucu.dart'ta).

import 'dart:math' as math; // atan2, cos, sin
import 'dart:typed_data'; // Float32List

import 'goruntu.dart'; // Goruntu, boyutlandir, afinKes, hsv, labLA ...

const yoloBoyut = 1024; // varsayılan YOLO girdi boyu (sunucuda YOLO_GORSEL = 1024); cihazda boy modelden okunur
const yoloGuven = 0.50; // tambur sayılacak en az güven (sunucuda YOLO_GUVEN)

/// YOLO'ya verilecek girdi ve fotoğrafa geri dönmek için gereken ölçek/kaydırma.
class YoloGirdisi {
  final Float32List tensor; // [1, 3, boy, en], RGB, 0–1
  final double oran; // fotoğraf → girdi ölçeği
  final int sol, ust; // gri dolgunun sol ve üst kalınlığı (piksel)
  final int en, boy; // girdinin eni ve boyu (ör. 640 × 640 ya da canlı şerit için 640 × 384)
  YoloGirdisi(this.tensor, this.oran, this.sol, this.ust, this.en, this.boy);
}

/// Ultralytics'in LetterBox'ı: oranı koruyarak [en] × [boy] girdiye sığdır, kalan yeri gri (114) ile doldur,
/// ortala. [boy] verilmezse kare girdi ([en] × [en]).
YoloGirdisi yoloGirdisi(Goruntu foto, [int en = yoloBoyut, int? boy]) {
  final b = boy ?? en; // girdinin boyu
  final r = math.min(b / foto.boy, en / foto.en); // sığdırma oranı (en ve boydan dar olanı belirler)
  final yeniEn = (foto.en * r).round(), yeniBoy = (foto.boy * r).round(); // yeni boyut
  final kucuk = boyutlandir(foto, yeniEn, yeniBoy); // INTER_LINEAR ile küçült/büyüt
  final dw = (en - yeniEn) / 2, dh = (b - yeniBoy) / 2; // iki yandaki dolgu
  final sol = (dw - 0.1).round(), ust = (dh - 0.1).round(); // ultralytics: round(d − 0,1)
  final alan = en * b; // bir kanalın eleman sayısı
  final tensor = Float32List(3 * alan)..fillRange(0, 3 * alan, 114 / 255.0); // önce hepsi gri
  for (var y = 0; y < yeniBoy; y++) {
    for (var x = 0; x < yeniEn; x++) {
      final p = (y * yeniEn + x) * 3; // küçük görüntüdeki piksel
      final q = (y + ust) * en + (x + sol); // girdideki yeri (satır uzunluğu = girdinin eni)
      tensor[q] = kucuk.rgb[p] / 255.0; // kırmızı kanal
      tensor[alan + q] = kucuk.rgb[p + 1] / 255.0; // yeşil kanal
      tensor[2 * alan + q] = kucuk.rgb[p + 2] / 255.0; // mavi kanal
    }
  }
  return YoloGirdisi(tensor, r, sol, ust, en, b);
}

/// Bulunan tambur kutusu (fotoğraf pikselleriyle): merkez, en, boy, açı (radyan), güven.
class TamburKutusu {
  final double cx, cy, en, boy, aci, guven;
  TamburKutusu(this.cx, this.cy, this.en, this.boy, this.aci, this.guven);

  /// Kutunun dört köşesi (ultralytics xywhr2xyxyxyxy ile aynı sıra).
  List<List<double>> koseler() {
    final c = math.cos(aci), s = math.sin(aci); // açının kosinüs/sinüsü
    final v1 = [en / 2 * c, en / 2 * s], v2 = [-boy / 2 * s, boy / 2 * c]; // yarım kenar vektörleri
    return [
      [cx + v1[0] + v2[0], cy + v1[1] + v2[1]],
      [cx + v1[0] - v2[0], cy + v1[1] - v2[1]],
      [cx - v1[0] - v2[0], cy - v1[1] - v2[1]],
      [cx - v1[0] + v2[0], cy - v1[1] + v2[1]],
    ];
  }
}

/// YOLO çıktısından en güvenli tamburu seçer. Ham çıktı [1, satir, N]: x, w girdinin enine, y, h boyuna göre 0–1,
/// sonra her sınıfın güveni (sınıf 0 = tambur), en sonda açı (radyan). obb_v2'de satir = 7 (tambur, barkod);
/// tek sınıflı modelde 6. Sunucuyla aynı: sınıf 0, güven ≥ 0,50, en güvenli tek kutu (NMS gerekmez).
/// Bulunamazsa null.
TamburKutusu? tamburuSec(Float32List cikti, int n, YoloGirdisi girdi, {int satir = 7}) {
  var enIyi = -1; // en güvenli adayın sırası
  var enIyiGuven = 0.0; // onun güveni
  for (var i = 0; i < n; i++) {
    final g = cikti[4 * n + i]; // 5. satır: tambur sınıfının güveni
    if (g > enIyiGuven) {
      enIyiGuven = g; // daha güvenli aday
      enIyi = i;
    }
  }
  if (enIyi < 0 || enIyiGuven < yoloGuven) return null; // tambur yok
  final i = enIyi; // seçilen aday
  // Dışa aktarılan model kutuyu girdiye böler: x ve eni girdinin ENİNE, y ve boyu BOYUNA (kare girdide aynı).
  final cx = (cikti[i] * girdi.en - girdi.sol) / girdi.oran; // girdiden fotoğrafa: dolguyu çıkar, ölçeği geri al
  final cy = (cikti[n + i] * girdi.boy - girdi.ust) / girdi.oran;
  final w = cikti[2 * n + i] * girdi.en / girdi.oran; // kutu eni
  final h = cikti[3 * n + i] * girdi.boy / girdi.oran; // kutu boyu
  final aci = cikti[(satir - 1) * n + i]; // son satır: açı (radyan)
  return TamburKutusu(cx, cy, w, h, aci, enIyiGuven);
}

/// sunucu/sayac_okuma/tambur.py tamburu_kes(): eğik kutuyu düzleştirip keser; pay eklenmez, uzun kenar yatay olur.
Goruntu tamburuKes(Goruntu foto, TamburKutusu k) {
  // Uzun kenarın yönü: en ≥ boy ise açının kendisi, değilse 90° döndürülmüşü
  final uzunX = k.en >= k.boy ? math.cos(k.aci) : -math.sin(k.aci);
  final uzunY = k.en >= k.boy ? math.sin(k.aci) : math.cos(k.aci);
  final en = f32(math.max(k.en, k.boy)), boy = f32(math.min(k.en, k.boy)); // minAreaRect float32 tutar
  var aci = math.atan2(uzunY, uzunX) * 180 / math.pi; // uzun kenarın açısı (derece)
  if (aci >= 90) aci -= 180; // Python'daki gibi −90..90 aralığına getir
  if (aci < -90) aci += 180;
  aci = f32(aci); // float32
  final cx = f32(k.cx), cy = f32(k.cy); // merkez (float32)
  final m = donmeMatrisi(cx, cy, aci); // kutuyu düz yapacak döndürme
  m[2] += en / 2 - cx; // döndürdükten sonra kutuyu sol üst köşeye kaydır
  m[5] += boy / 2 - cy;
  final cEn = math.max(1, en.toInt()), cBoy = math.max(1, boy.toInt()); // çıktı boyutu (int() kesme)
  return afinKes(foto, m, cEn, cBoy); // döndür + kes
}

/// Kırmızı sınır sonucu: sınırın x'i, kırpıntı ters mi, artış miktarı, bulunduğu tur.
class KirmiziSinir {
  final int x; // sınır sütunu
  final bool ters; // kırmızı solda çıktıysa true (kırpıntı 180° ters)
  final double artis; // kırmızılıktaki artış
  final String tur; // "göreli", "canlı" ya da "soluk"
  final double? kontrast; // göreli yöntemde kırmızı alan ile rakam alanı arasındaki a* farkı
  KirmiziSinir(this.x, this.ters, this.artis, this.tur, {this.kontrast});
}

// Mutlak yöntemin iki turu: önce canlı kırmızı, bulunamazsa soluk kırmızı (ad, en az doygunluk, en az artış)
const _turlar = [('canlı', 100, 0.08), ('soluk', 40, 0.06)];

// Göreli yöntemin eşikleri (sunucu/sayac_okuma/tambur.py GORELI_*; ölçümden önce seçildi, ölçüme göre ayarlanmadı)
const _goreliEnAzKontrast = 6.0; // kırmızı alan ile rakam alanı arasında en az a* farkı
const _goreliEnAzArtis = 0.35; // 0–1'e ölçeklenmiş kırmızılıkta geçişte en az artış
const _goreliEnAzParlaklik = 40; // bundan karanlık pikseller (siyah rakam, gölge) sayılmaz (L, 0–255)

/// np.convolve(dizi, ones(k)/k, mode="same"). [kenarUzat] true ise önce iki uca k uç değer eklenir
/// (np.pad(mode="edge")), sonra eklenen kısım atılır: kenarda değer düşmez.
List<double> _yumusat(List<double> dizi, int k, {bool kenarUzat = false}) {
  final n = dizi.length; // eleman sayısı
  final sonuc = List<double>.filled(n, 0); // yumuşatılmış dizi
  final kaydir = (k - 1) ~/ 2; // "same" modunun merkez kayması
  for (var i = 0; i < n; i++) {
    var top = 0.0; // pencere toplamı
    for (var j = 0; j < k; j++) {
      var idx = i + kaydir - j; // tam evrişimde katkı veren eleman
      if (kenarUzat) {
        idx = idx.clamp(0, n - 1); // uzatılmış uçta: en yakın uç değer
      } else if (idx < 0 || idx >= n) {
        continue; // uzatılmamış uçta: dizinin dışı 0 sayılır
      }
      top += dizi[idx] * (1.0 / k);
    }
    sonuc[i] = top;
  }
  return sonuc;
}

/// İki yöntemin ortak sonu: kırmızılık dizisinden (sütun başına) en büyük geçişi bulur.
/// Kırmızının ağırlık merkezi soldaysa diziyi ters çevirir; geçiş [enAzArtis]'tan küçükse null.
KirmiziSinir? _gecisBul(List<double> oran, double enAzArtis, String tur, {double? kontrast}) {
  final genislik = oran.length; // tamburun piksel eni
  final toplam = oran.fold(0.0, (a, b) => a + b); // toplam kırmızılık
  var agirlik = 0.0; // kırmızının ortalama yeri
  for (var x = 0; x < genislik; x++) {
    agirlik += x * oran[x];
  }
  agirlik /= toplam;
  final ters = agirlik < 0.4 * genislik; // kırmızı soldaysa kırpıntı ters gelmiş
  if (ters) oran = oran.reversed.toList(); // sütunları tersten oku

  double ortalama(int a, int b) {
    // oran[a:b] ortalaması (Python dilimi gibi sınırlar kırpılır)
    a = math.max(0, a);
    b = math.min(genislik, b);
    if (b <= a) return double.nan; // boş dilim (numpy: nan)
    var s = 0.0;
    for (var i = a; i < b; i++) {
      s += oran[i];
    }
    return s / (b - a);
  }

  final pencere = math.max(4, genislik ~/ 8); // karşılaştırılacak sol/sağ bölgenin eni
  var enIyiArtis = 0.0, esik = 0.0; // şimdiye kadarki en iyi aday
  int? sinir;
  for (var x = (0.25 * genislik).toInt(); x < (0.9 * genislik).toInt(); x++) {
    final sol = ortalama(x - pencere, x); // x'in solundaki ortalama kırmızılık
    final sag = ortalama(x, x + pencere); // x'in sağındaki ortalama kırmızılık
    if (sag - sol > enIyiArtis) {
      enIyiArtis = sag - sol; // daha büyük artış
      sinir = x;
      esik = (sol + sag) / 2;
    }
  }
  if (sinir == null || enIyiArtis < enAzArtis) return null; // artış çok küçükse kırmızı yok say

  final aday = sinir; // en büyük artışın sütunu
  for (var x = math.max(0, aday - pencere ~/ 2); x < aday + pencere ~/ 2; x++) {
    if (oran[x] >= esik) {
      sinir = x; // kırmızılığın yarı yola ulaştığı ilk sütun = asıl sınır
      break;
    }
  }
  return KirmiziSinir(sinir!, ters, enIyiArtis, tur, kontrast: kontrast);
}

/// Mutlak yöntemin tek turu: HSV eşiğiyle kırmızının başladığı sütunu bulur (sunucu/sayac_okuma/tambur.py kirmizi_sinir_bul).
KirmiziSinir? _sinirBul(Goruntu t, int enAzDoygunluk, double enAzArtis, String tur) {
  final genislik = t.en; // tamburun piksel eni
  final oran = List<double>.filled(genislik, 0); // her sütunda kırmızı piksel oranı
  for (var x = 0; x < genislik; x++) {
    var say = 0; // bu sütundaki kırmızı piksel sayısı
    for (var y = 0; y < t.boy; y++) {
      final p = (y * genislik + x) * 3; // pikselin yeri
      final hsvDeger = hsv(t.rgb[p], t.rgb[p + 1], t.rgb[p + 2]); // ton/doygunluk/parlaklık
      final ton = hsvDeger >> 16, doy = (hsvDeger >> 8) & 255, par = hsvDeger & 255; // paketi aç
      final kirmiziTon = ton <= 12 || ton >= 160; // OpenCV'de ton 0–180; kırmızı iki uçta
      if (kirmiziTon && doy >= enAzDoygunluk && par >= 50) say++; // gri ve karanlık sayılmaz
    }
    oran[x] = say / t.boy; // sütunun kırmızı oranı (0–1)
  }
  final yumusak = _yumusat(oran, math.max(3, genislik ~/ 80)); // küçük gürültüyü bastır
  final toplam = yumusak.fold(0.0, (a, b) => a + b); // toplam kırmızılık
  if (toplam < 0.02 * genislik) return null; // neredeyse hiç kırmızı yoksa sınır yok
  return _gecisBul(yumusak, enAzArtis, tur);
}

/// Mutlak yöntem (HSV): önce canlı, bulamazsa soluk kırmızıyla dener (sunucu/sayac_okuma/tambur.py kirmizi_sinir_mutlak).
KirmiziSinir? kirmiziSinirMutlak(Goruntu tambur) {
  for (final (tur, doy, artis) in _turlar) {
    final s = _sinirBul(tambur, doy, artis, tur); // bu turda dene
    if (s != null) return s;
  }
  return null; // iki turda da kırmızı yok
}

/// numpy.percentile (doğrusal ara değer): sıralı dizide yüzde [yuzde]'lik değer.
double _yuzdelik(List<double> sirali, double yuzde) {
  final konum = yuzde / 100 * (sirali.length - 1); // ondalıklı sıra
  final alt = konum.floor(), ust = konum.ceil(); // iki komşu sıra
  return sirali[alt] + (sirali[ust] - sirali[alt]) * (konum - alt); // aradaki değer
}

/// Göreli yöntem: her sütunun ortalama a* değerini (Lab, yeşil − / kırmızı +) tamburun en az kırmızı
/// sütunlarına göre ölçer; renk kaymasına (mavi/yeşil ton, soluk renk) dayanıklı
/// (sunucu/sayac_okuma/tambur.py kirmizi_sinir_goreli).
KirmiziSinir? kirmiziSinirGoreli(Goruntu t) {
  final genislik = t.en; // tamburun piksel eni
  final profil = List<double>.filled(genislik, double.nan); // sütunun ortalama a*'ı (karanlık sütun: nan)
  final gecerliler = <double>[]; // nan olmayan sütun değerleri (ortanca için)
  for (var x = 0; x < genislik; x++) {
    var top = 0.0; // geçerli piksellerin a* toplamı
    var say = 0; // geçerli piksel sayısı
    for (var y = 0; y < t.boy; y++) {
      final p = (y * genislik + x) * 3; // pikselin yeri
      final la = labLA(t.rgb[p], t.rgb[p + 1], t.rgb[p + 2]); // L ve a*
      if ((la >> 8) >= _goreliEnAzParlaklik) {
        top += (la & 255) - 128; // a*: 0 nötr, + kırmızı, − yeşil
        say++;
      }
    }
    if (say > 0) {
      profil[x] = top / say; // sütun ortalaması
      gecerliler.add(profil[x]);
    }
  }
  if (gecerliler.isEmpty) return null; // bütün tambur karanlık
  gecerliler.sort(); // ortanca için sırala
  final m = gecerliler.length; // geçerli sütun sayısı
  final ortanca = m.isOdd ? gecerliler[m ~/ 2] : (gecerliler[m ~/ 2 - 1] + gecerliler[m ~/ 2]) / 2; // np.nanmedian
  for (var x = 0; x < genislik; x++) {
    if (profil[x].isNaN) profil[x] = ortanca; // karanlık sütunlara ortanca değeri ver
  }
  final yumusak = _yumusat(profil, math.max(3, genislik ~/ 80), kenarUzat: true); // komşularla ortala
  final sirali = [...yumusak]..sort(); // yüzdelikler için
  final taban = _yuzdelik(sirali, 10), tepe = _yuzdelik(sirali, 90); // en az ve en çok kırmızı sütunlar
  final kontrast = tepe - taban; // iki alan arasındaki a* farkı
  if (kontrast < _goreliEnAzKontrast) return null; // fark çok küçükse kırmızı alan seçilemiyor
  final oran = [for (final v in yumusak) ((v - taban) / kontrast).clamp(0.0, 1.0)]; // 0–1'e ölçekle
  return _gecisBul(oran, _goreliEnAzArtis, 'göreli', kontrast: kontrast);
}

/// Karma (sunucu/sayac_okuma/tambur.py kirmizi_sinir): önce göreli yöntem, kırmızı bulamazsa mutlak (canlı, soluk).
/// Ölçüm (834 fotoğraf, OCR doğruluğu): mutlak 788 → karma 809; yapay mavi tonda 679 → 743.
KirmiziSinir? kirmiziSinir(Goruntu tambur) => kirmiziSinirGoreli(tambur) ?? kirmiziSinirMutlak(tambur);

/// Tamburu gerekirse 180° çevirir ve kırmızının solunu keser (endeks bu parçadadır).
Goruntu kirmizininSolu(Goruntu tambur, KirmiziSinir s) {
  final t = s.ters ? dondur180(tambur) : tambur; // kırmızı solda çıktıysa düz çevir
  return solunuKes(t, math.max(1, s.x - 2)); // sınırın 2 piksel solundan kes (çerçeve girmesin)
}
