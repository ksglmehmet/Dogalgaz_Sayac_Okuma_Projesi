// Canlı okuma ekranı (4. sürüm): kamera açık; kullanıcı tamburu ekrandaki HEDEF ŞERİDE hizalar.
//
// Neden böyle (sahada gözlendi): el titriyor, YOLO çerçevesi ~3 sn gecikmeyle çiziliyordu,
// tamburu hedeflemek zordu. Yöntem:
//   1. Hedefleme YOLO'yu beklemez: ekranda sabit bir şerit var, tambur oraya getirilir.
//   2. En net kare seçilir: her karenin şerit netliği (Laplace varyansı) ölçülür ve en neti saklanır.
//      Seçim OKUMA SÜRERKEN de sürer: okuyucu boşalır boşalmaz o ana kadarki en net kare beklemeden gönderilir.
//   3. Yalnızca şerit okunur: şerit RGB'ye çevrilir ve YOLO (GPU) ile okunur.
//   4. Son 5 okumanın 3'ünde aynı endeks çıkınca okuma "kesinleşir": telefon titrer, sonuç gösterilir.
//
// Kare hızı: varsayılan 30 kare/sn, üstteki düğmeyle 15'e alınabilir (pil karşılaştırması).
//   - Kare hızı YOLO'yu hızlandırmaz (bir okuma ~490 ms); aday kare sayısını ve pozlamayı değiştirir.
//   - 30 kare/sn'de kamera bir kareyi en çok ~33 ms pozlar, 15'te ~66 ms: loş dolapta 15'te el titremesi
//     daha çok bulanıklık yapar.
//   - 3. sürümde seçim okuma bittikten sonra başlıyordu (5 kare ≈ 0,33 sn bekleme + 0,49 sn okuma). Artık
//     seçim okumayla aynı anda yapılır: döngü ≈ okuma süresi, okuma başına ~15 aday (30 kare/sn'de).
//
// Pil için (3. sürümden):
//   - Kesinleşince, kullanıcı dondurunca ya da 15 sn tambur bulunamayınca kare akışı ve önizleme durur
//     (kamera sensörü ve görüntü işleme boşta kalır); ekrana dokununca sürer.
//   - Seçilen en net kare bile bulanıksa (görülen en yüksek netliğin %35'inin altı) YOLO çalıştırılmaz.


import 'package:camera/camera.dart'; // kamera önizlemesi ve kare akışı
import 'package:flutter/material.dart'; // ekran bileşenleri
import 'package:flutter/services.dart'; // PlatformException: kayıt hatasının mesajı
import 'package:sayac_okuma_hatti/sayac_okuma_hatti.dart'; // SayacOkuyucu, KameraKaresi, netlik, titret

import 'kayit.dart'; // okumayiKaydet, dogruEndeksiSor: Doğru/Yanlış kayıtları
import 'pil_olcer.dart'; // pilOlcer: okuma sayısı ve anlık akım

const _seritUst = 0.33125; // hedef şeridin üst kenarı (görüntü boyunun oranı; şerit ekranın ortasında)
// Hedef şeridin boyu (tambur + el titremesi payı). 720×1280 karede 720×432 = 640×384 YOLO girdisiyle aynı oran:
// şerit YOLO'suna dolgusuz sığar (önce 0,34 idi; fark 3 piksel).
const _seritBoy = 0.3375;
const _kareHizlari = [30, 15]; // seçilebilen kamera kare hızları (saniyede); ilki varsayılan
const _enAzAday = 3; // okuyucu boşken en net kare en az kaç kare içinden seçilir (30 kare/sn'de 0,1 sn)
const _netlikEsigi = 0.35; // seçilen kare bu oranın altındaysa (görülen en netine göre) okunmaz
const _beklemeSiniri = Duration(seconds: 15); // bu süre tambur bulunamazsa okuma duraklar
const _pencere = 5; // kesinlik için bakılan son okuma sayısı
const _enAz = 3; // bunların en az kaçı aynı olmalı

/// Seçili kare hızı. Ekran kapanıp açılınca da hatırlansın diye ekranın dışında tutulur.
int _kareHizi = _kareHizlari.first;

/// Şerit hangi YOLO ile okunsun: true = 640×384 şerit modeli (dolgusuz), false = 640×640 fotoğraf modeli.
/// Telefonda iki modeli aynı koşulda karşılaştırmak için.
bool _seritYolosu = true;

class CanliEkran extends StatefulWidget {
  final SayacOkuyucu okuyucu;
  const CanliEkran(this.okuyucu, {super.key});

  @override
  State<CanliEkran> createState() => _CanliEkranDurumu();
}

class _CanliEkranDurumu extends State<CanliEkran> with WidgetsBindingObserver {
  CameraController? _kamera; // kamera denetleyicisi
  String? _hata; // kamera açılamadıysa
  bool _mesgul = false; // bir kare okunuyorsa yenisi gönderilmez
  bool _dondu = false; // okuma durdu mu (kesinleşti, kullanıcı dondurdu ya da uzun süre tambur yok)
  bool _akisAcik = false; // kamera kare akışı ve önizleme çalışıyor mu
  String? _durmaNedeni; // ekranda gösterilecek neden (kesin okumada null)
  bool _fener = false; // fener (flaş ışığı) açık mı
  OkumaSonucu? _son; // son okuma
  String? _kesin; // kesinleşmiş endeks
  final List<String?> _sonOkumalar = []; // son okumaların endeksleri (null: okunamadı)
  int _okumaSayisi = 0; // yapılan okuma sayısı
  int _atlanan = 0; // bulanık olduğu için okunmayan seçim sayısı
  DateTime _sonTambur = DateTime.now(); // en son tambur bulunan an (bekleme sınırı için)

  // En net kare seçimi
  KameraKaresi? _enNet; // şu ana kadarki en net kare (kopyası)
  double _enNetDeger = -1; // onun netliği
  int _bakilan = 0; // seçim için bakılan kare sayısı (son gönderimden beri)
  int _kareNo = 0; // gelen kare sayacı (göstergeyi 3 karede bir yenilemek için)
  double _anlikNetlik = 0; // son ölçülen netlik (göstergede)
  double _netlikTavan = 1; // görülen en yüksek netlik (göstergeyi ölçeklemek için; yavaşça azalır)
  int _sonAday = 0; // son gönderilen kare kaç aday içinden seçildi

  // Ölçümler (15 ve 30 kare/sn'yi karşılaştırmak için)
  int _saniyeKaresi = 0; // bu saniyede gelen kare sayısı
  DateTime _saniyeBasi = DateTime.now(); // bu saniyenin başı
  double _olculenKareHizi = 0; // kameranın gerçekte verdiği kare hızı (istenenden farklı olabilir)
  DateTime? _sonGonderim; // son kare okumaya ne zaman gönderildi
  double _donguMs = 0; // iki gönderim arası süre (yumuşatılmış ortalama)
  DateTime _okumaBasi = DateTime.now(); // kare akışının başladığı an (kesinleşme süresi için)
  final List<int> _kesinlesmeMs = []; // bu kare hızında kesinleşme süreleri (ms)

  // Kayıt (Doğru/Yanlış): son okumaların kareleri saklanır, kaydederken en iyisi seçilir
  final List<_Aday> _adaylar = []; // son [_pencere] okuma: sonuç + okunan kare + netlik
  int _bekleyenKayit = 0; // arka planda yazılmakta olan kayıt sayısı
  int _oturumKaydi = 0; // bu ekranda yapılan kayıt sayısı
  String? _kayitAdi; // son kaydın dosya adı (panelde)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this); // uygulama arka plana gidince kamerayı kapatmak için
    pilOlcer.addListener(_pilDegisti); // ölçüm sürüyorsa alt panelde anlık akımı göster
    _kameraAc();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pilOlcer.removeListener(_pilDegisti);
    _kamera?.dispose(); // kamerayı bırak
    super.dispose();
  }

  void _pilDegisti() {
    if (mounted && pilOlcer.calisiyor) setState(() {}); // anlık akımı yenile
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState durum) {
    if (durum == AppLifecycleState.inactive || durum == AppLifecycleState.paused) {
      if (_kamera == null) return; // kamera henüz açılmadıysa (ör. izin penceresi) dokunma
      _kamera?.dispose(); // arka planda kamera açık kalmasın
      _kamera = null;
      _akisAcik = false;
      _fener = false; // kamera kapanınca fener de söner
      if (mounted) setState(() {});
    } else if (durum == AppLifecycleState.resumed && _kamera == null) {
      _kameraAc(); // geri gelince yeniden aç
    }
  }

  /// Arka kamerayı açar; okuma durmamışsa kare akışını başlatır.
  Future<void> _kameraAc() async {
    try {
      final kameralar = await availableCameras(); // telefondaki kameralar
      final arka = kameralar.firstWhere((k) => k.lensDirection == CameraLensDirection.back,
          orElse: () => kameralar.first); // arka kamera
      final k = CameraController(
        arka,
        ResolutionPreset.high, // 1280×720 civarı
        enableAudio: false, // ses gerekmez
        imageFormatGroup: ImageFormatGroup.yuv420, // kare biçimi
        fps: _kareHizi, // seçili kare hızı (30 ya da 15)
      );
      await k.initialize(); // kamerayı başlat
      await k.setFocusMode(FocusMode.auto); // sürekli otomatik odak
      if (!mounted) {
        await k.dispose();
        return;
      }
      setState(() {
        _kamera = k;
        _hata = null;
      });
      if (_dondu) {
        await k.pausePreview(); // okuma durmuştu: önizleme de dursun
      } else {
        await _akisiBaslat();
      }
    } catch (e) {
      if (mounted) setState(() => _hata = 'Kamera açılamadı: $e');
    }
  }

  /// Kare akışını ve önizlemeyi başlatır (duraklatılmışsa sürdürür).
  Future<void> _akisiBaslat() async {
    final k = _kamera;
    if (k == null || _akisAcik) return;
    _akisAcik = true;
    _sonTambur = DateTime.now(); // bekleme süresi yeniden başlar
    _okumaBasi = DateTime.now(); // kesinleşme süresi buradan sayılır
    _sonGonderim = null; // döngü ölçümü yeniden başlar
    _donguMs = 0;
    _saniyeKaresi = 0;
    _saniyeBasi = DateTime.now();
    _enNet = null;
    _enNetDeger = -1;
    _bakilan = 0;
    if (k.value.isPreviewPaused) await k.resumePreview(); // önizleme durmuşsa sürdür
    await k.startImageStream(_kareGeldi); // her yeni karede _kareGeldi çağrılır
    if (_fener) await k.setFlashMode(FlashMode.torch); // fener açıktıysa geri yak
  }

  /// Kare akışını ve önizlemeyi durdurur; feneri söndürür (pil).
  Future<void> _akisiDurdur() async {
    final k = _kamera;
    if (k == null || !_akisAcik) return;
    _akisAcik = false;
    try {
      await k.stopImageStream(); // kare gelmesin
      if (_fener) await k.setFlashMode(FlashMode.off); // fener sönsün (durum hatırlanır)
      await k.pausePreview(); // önizleme de dursun: kamera boşta kalır
    } catch (_) {} // kamera bu arada kapandıysa önemli değil
  }

  /// Okumayı durdurur ve nedenini yazar ([neden] null: kesin okuma).
  void _durdur(String? neden) {
    setState(() {
      _dondu = true;
      _durmaNedeni = neden;
    });
    _akisiDurdur();
  }

  /// Duraklatılmış okumayı sürdürür (kesin sonuç korunmaz; yeni okuma başlar).
  void _surdur() {
    setState(() {
      _dondu = false;
      _durmaNedeni = null;
    });
    _akisiBaslat();
  }

  /// Kamera her kare verdiğinde çağrılır (saniyede ~30 ya da ~15). Netliği ölçer, en net kareyi saklar
  /// (okuma sürerken de); okuyucu boşsa ve en az [_enAzAday] kareye bakıldıysa en netini okumaya gönderir.
  void _kareGeldi(CameraImage kare) {
    final k = _kamera;
    if (_dondu || k == null) return;
    final simdi = DateTime.now();
    if (simdi.difference(_sonTambur) > _beklemeSiniri) {
      _durdur('${_beklemeSiniri.inSeconds} sn tambur bulunamadı; sürdürmek için ekrana dokunun'); // pil
      return;
    }
    // Kameranın gerçekte verdiği kare hızını ölç (istenen hız her telefonda uygulanmayabilir)
    _saniyeKaresi++;
    final gecen = simdi.difference(_saniyeBasi).inMilliseconds;
    if (gecen >= 1000) {
      _olculenKareHizi = _saniyeKaresi * 1000 / gecen;
      _saniyeKaresi = 0;
      _saniyeBasi = simdi;
    }
    _kareNo++;
    final p = kare.planes; // Y, U, V düzlemleri
    // Önce kopyasız bir görünümle netliği ölç (baytlar yalnızca bu çağrı sürerken geçerlidir)
    KameraKaresi yap(bool kopya) => KameraKaresi(
          kare.width,
          kare.height,
          kopya ? Uint8List.fromList(p[0].bytes) : p[0].bytes,
          kopya ? Uint8List.fromList(p[1].bytes) : p[1].bytes,
          kopya ? Uint8List.fromList(p[2].bytes) : p[2].bytes,
          p[0].bytesPerRow,
          p[1].bytesPerRow,
          p[1].bytesPerPixel ?? 1,
          k.description.sensorOrientation, // sensörün telefona göre açısı
          seritUst: _seritUst,
          seritBoy: _seritBoy,
        );
    final n = netlik(yap(false)); // şeridin netliği
    _anlikNetlik = n;
    _netlikTavan = n > _netlikTavan ? n : _netlikTavan * 0.995; // tavan yavaşça iner (sahne değişince uyum)
    if (n > _enNetDeger) {
      _enNet = yap(true); // daha net: kopyasını sakla (15 adayda ortalama ~3 kopya)
      _enNetDeger = n;
    }
    _bakilan++;
    if (!_mesgul && _bakilan >= _enAzAday) {
      _gonder(); // okuyucu boş ve yeterince aday var
    } else if (_kareNo % 3 == 0) {
      setState(() {}); // yalnızca netlik göstergesi; her karede çizmek gerekmez
    }
  }

  /// O ana kadarki en net kareyi okumaya gönderir (yeterince netse) ve seçimi sıfırlar.
  /// Hem kare gelince hem de bir okuma bitince çağrılır: okuma sürerken biriken en net kare beklemeden gider.
  void _gonder() {
    final gonder = _enNet;
    if (gonder == null || _mesgul || _dondu) return;
    final yeterli = _enNetDeger >= _netlikEsigi * _netlikTavan; // bulanık seçimde YOLO'yu hiç çalıştırma
    final netlikOrani = _enNetDeger / _netlikTavan; // seçilen karenin göreli netliği (kayıt için)
    final aday = _bakilan;
    _enNet = null;
    _enNetDeger = -1;
    _bakilan = 0;
    if (!yeterli) {
      setState(() => _atlanan++);
      return;
    }
    // Döngü süresi: iki gönderim arası (okuma süresine yakınsa seçim okumayı bekletmiyor demektir)
    final simdi = DateTime.now();
    if (_sonGonderim != null) {
      final fark = simdi.difference(_sonGonderim!).inMilliseconds.toDouble();
      _donguMs = _donguMs == 0 ? fark : _donguMs * 0.7 + fark * 0.3; // yumuşatılmış ortalama
    }
    _sonGonderim = simdi;
    _sonAday = aday;
    _mesgul = true;
    setState(() {});
    widget.okuyucu
        .kareOku(gonder, goruntuleriVer: true, seritYolo: _seritYolosu)
        .then((s) => _sonucGeldi(s, _Aday(s, gonder, netlikOrani)))
        .catchError((Object e) {
      if (mounted) setState(() => _hata = '$e');
    }).whenComplete(() {
      _mesgul = false;
      if (mounted && _bakilan >= _enAzAday) _gonder(); // okuma sürerken toplanan en net kare hemen gitsin
    });
  }

  /// Okuma sonucu: son okumalara ekle, kesinleştiyse titret ve durdur.
  void _sonucGeldi(OkumaSonucu s, _Aday aday) {
    if (!mounted || _dondu) return;
    pilOlcer.okumaYapildi(); // ölçüm sürüyorsa okuma sayısına ekle
    if (s.durum != OkumaDurumu.tamburBulunamadi) _sonTambur = DateTime.now(); // tambur görüldü: bekleme sıfırlanır
    _sonOkumalar.add(s.endeks);
    if (_sonOkumalar.length > _pencere) _sonOkumalar.removeAt(0); // en eskisini at
    _adaylar.add(aday); // kareyi de sakla (kayıt için)
    if (_adaylar.length > _pencere) _adaylar.removeAt(0);
    final sayim = <String, int>{}; // endeks → kaç kez
    for (final e in _sonOkumalar) {
      if (e != null) sayim[e] = (sayim[e] ?? 0) + 1;
    }
    String? yeniKesin;
    for (final e in sayim.entries) {
      if (e.value >= _enAz) yeniKesin = e.key; // yeterince tekrarlandı
    }
    setState(() {
      _son = s;
      _okumaSayisi++;
    });
    if (yeniKesin != null) {
      _kesin = yeniKesin;
      _kesinlesmeMs.add(DateTime.now().difference(_okumaBasi).inMilliseconds); // kesinleşme süresi
      _durdur(null); // okuma tamam: kamera akışı dursun
      titret(); // kullanıcıya haber ver (Android titreşim servisi)
    }
  }

  /// Yeni sayaç için baştan başla.
  void _yeniOkuma() {
    setState(() {
      _kesin = null;
      _sonOkumalar.clear();
      _adaylar.clear();
      _son = null;
      _okumaSayisi = 0;
      _atlanan = 0;
    });
    _surdur();
  }

  /// Ekranda gösterilen sonuç: kesinleşmiş endeks, yoksa son okuma.
  String? get _gosterilen => _kesin ?? _son?.endeks;

  /// Kaydedilecek en iyi kare: gösterilen endeksi veren okumalar içinde OCR güveni en yüksek olanın karesi.
  /// Gösterilen yoksa (okunamadı) tamburu bulunan son okuma, o da yoksa son okuma.
  _Aday? _enIyiAday() {
    if (_adaylar.isEmpty) return null;
    final g = _gosterilen;
    final ayni = _adaylar.where((a) => g != null && a.sonuc.endeks == g).toList();
    if (ayni.isNotEmpty) {
      return ayni.reduce((a, b) => b.sonuc.ocrGuven > a.sonuc.ocrGuven ? b : a);
    }
    return _adaylar.lastWhere((a) => a.sonuc.kose != null, orElse: () => _adaylar.last);
  }

  /// "Doğru" ([dogru] true): gösterilen endeksle kaydeder. "Yanlış": doğru endeksi sorar, onunla kaydeder.
  /// Karar verilir verilmez yeni okuma başlar ("Yeni okuma"ya basmak gerekmez; hızlı test için);
  /// kayıt (JPEG + dosyalar) arka planda yazılır. Başarıda bildirim yok (test hızını kesiyordu), yalnızca hatada.
  Future<void> _kaydet(bool dogru) async {
    final aday = _enIyiAday();
    if (aday == null) return;
    final gosterilen = _gosterilen;
    final dogruEndeks = dogru ? gosterilen : await dogruEndeksiSor(context, gosterilen);
    if (dogruEndeks == null || !mounted) return; // vazgeçildi
    // Yeni okuma durumu sıfırlamadan önce kayda girecek bilgileri al
    final kesinlesti = _kesin != null;
    final sonOkumalar = List.of(_sonOkumalar);
    final ek = <String, Object?>{
      'kare_hizi': _kareHizi,
      'olculen_kare_hizi': double.parse(_olculenKareHizi.toStringAsFixed(1)),
      'netlik_orani': double.parse(aday.netlikOrani.toStringAsFixed(3)), // görülen en netine göre
      'fener': _fener,
      'kesinlesme_ms': kesinlesti && _kesinlesmeMs.isNotEmpty ? _kesinlesmeMs.last : null,
    };
    _yeniOkuma(); // kamera hemen yeniden okumaya başlar
    setState(() => _bekleyenKayit++);
    String? hata;
    try {
      final yol = await okumayiKaydet(
        sonuc: aday.sonuc,
        kare: aday.kare,
        dogruEndeks: dogruEndeks,
        gosterilen: gosterilen,
        kesinlesti: kesinlesti,
        sonOkumalar: sonOkumalar,
        ek: ek,
      );
      _kayitAdi = yol.split('/').last; // panelde gösterilir
      _oturumKaydi++;
    } catch (e) {
      hata = 'Kaydedilemedi: ${e is PlatformException ? e.message : e}';
    }
    if (!mounted) return;
    setState(() => _bekleyenKayit--);
    if (hata != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hata)));
  }

  /// Kare hızını 30 ↔ 15 değiştirir. Kare hızı kamera açılırken verildiği için kamera kapatılıp yeniden açılır.
  /// Kesinleşme süreleri sıfırlanır (her kare hızı kendi ölçümünü toplar).
  Future<void> _kareHiziDegistir() async {
    final eski = _kamera;
    if (eski == null) return;
    _kareHizi = _kareHizlari[(_kareHizlari.indexOf(_kareHizi) + 1) % _kareHizlari.length]; // sıradaki hız
    setState(() {
      _kamera = null; // önizleme kaybolur, bekleme göstergesi çıkar
      _akisAcik = false;
      _olculenKareHizi = 0;
      _kesinlesmeMs.clear();
    });
    await eski.dispose(); // eski kamerayı bırak
    await _kameraAc(); // yeni kare hızıyla aç (fener açıksa _akisiBaslat yeniden yakar)
  }

  /// Fener (flaş ışığını sürekli yak) aç/kapa: karanlık sayaç dolapları için.
  Future<void> _fenerDegistir() async {
    final k = _kamera;
    if (k == null) return;
    _fener = !_fener;
    if (_akisAcik) await k.setFlashMode(_fener ? FlashMode.torch : FlashMode.off); // durmuşken yakma
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final k = _kamera;
    final s = _son;
    final tema = Theme.of(context).textTheme;
    final netOran = (_anlikNetlik / _netlikTavan).clamp(0.0, 1.0); // gösterge (0–1)
    final pil = pilOlcer.calisiyor ? pilOlcer.son : null; // ölçüm sürüyorsa anlık pil durumu
    return Scaffold(
      appBar: AppBar(title: const Text('Canlı okuma'), actions: [
        TextButton(
          onPressed: () => setState(() {
            _seritYolosu = !_seritYolosu; // şerit YOLO'su ↔ kare YOLO
            _kesinlesmeMs.clear(); // her model kendi kesinleşme ölçümünü toplasın
            _donguMs = 0;
          }),
          child: Text(_seritYolosu ? '640×384' : '640×640'),
        ),
        TextButton(
          onPressed: k == null ? null : _kareHiziDegistir, // 30 ↔ 15 (pil karşılaştırması)
          child: Text('$_kareHizi kare/sn'),
        ),
        IconButton(
          tooltip: 'Fener',
          onPressed: k == null ? null : _fenerDegistir,
          icon: Icon(_fener ? Icons.flashlight_off : Icons.flashlight_on),
        ),
      ]),
      body: Column(children: [
        Expanded(
          child: Center(
            child: _hata != null
                ? Padding(padding: const EdgeInsets.all(16), child: Text(_hata!, style: const TextStyle(color: Colors.red)))
                : k == null || !k.value.isInitialized
                    ? const CircularProgressIndicator()
                    : GestureDetector(
                        onTap: _dondu && _kesin == null ? _surdur : null, // duraklatıldıysa dokununca sürer
                        child: CameraPreview(k,
                            child: CustomPaint(
                              painter: _Cizer(s, _kesin != null), // hedef şerit + tambur çerçevesi
                              child: _durmaNedeni == null
                                  ? const SizedBox.expand()
                                  : Container(
                                      color: Colors.black54,
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.all(24),
                                      child: Text(_durmaNedeni!,
                                          textAlign: TextAlign.center,
                                          style: tema.titleMedium?.copyWith(color: Colors.white)),
                                    ),
                            )),
                      ),
          ),
        ),
        // Alt panel
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          color: _kesin != null ? Colors.green.shade100 : Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(_kesin != null ? Icons.check_circle : Icons.center_focus_weak,
                  color: _kesin != null ? Colors.green : Colors.grey),
              const SizedBox(width: 8),
              Expanded(child: Text(_kesin ?? 'Tamburu şeride hizalayın', style: tema.headlineMedium)),
            ]),
            if (!_dondu)
              Row(children: [
                Text('Netlik ', style: tema.bodySmall),
                Expanded(
                  child: LinearProgressIndicator(
                    value: netOran,
                    color: netOran > 0.6 ? Colors.green : (netOran > _netlikEsigi ? Colors.orange : Colors.red),
                  ),
                ),
              ]),
            if (s != null)
              Text(
                  'Son okuma: ${s.endeks ?? s.durum}'
                  '${s.endeks != null ? ' (OCR %${(s.ocrGuven * 100).toStringAsFixed(0)})' : ''}'
                  ' · ${s.sureMs['Toplam']} ms (YOLO ${s.yoloModeli}) · okuma $_okumaSayisi'
                  '${_atlanan > 0 ? ' · bulanık atlanan $_atlanan' : ''}',
                  style: tema.bodySmall),
            // Kare hızı ölçümü: kameranın gerçek hızı, döngü süresi, aday sayısı, kesinleşme süresi
            Text(
                'Kamera ${_olculenKareHizi.toStringAsFixed(0)} kare/sn (istenen $_kareHizi)'
                '${_donguMs > 0 ? ' · döngü ${_donguMs.toStringAsFixed(0)} ms' : ''}'
                '${_sonAday > 0 ? ' · $_sonAday aday' : ''}'
                '${_kesinlesmeMs.isNotEmpty ? '\nKesinleşme: son ${(_kesinlesmeMs.last / 1000).toStringAsFixed(1)} sn'
                    ' · ortalama ${(_kesinlesmeMs.reduce((a, b) => a + b) / _kesinlesmeMs.length / 1000).toStringAsFixed(1)} sn'
                    ' (${_kesinlesmeMs.length} sayaç)' : ''}',
                style: tema.bodySmall),
            if (pil != null)
              Text('Pil: anlık ${pil.akimMa.toStringAsFixed(0)} mA · ortalama ${pilOlcer.ortalamaMa.toStringAsFixed(0)} mA'
                  ' · kamera ${_akisAcik ? 'açık ($_kareHizi kare/sn)' : 'durdu'}',
                  style: tema.bodySmall),
            if (s?.kirpintiPng != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SizedBox(height: 40, child: Image.memory(s!.kirpintiPng!, gaplessPlayback: true)),
              ),
            // Kayıt: okuma durduysa (kesinleşti ya da donduruldu) sonuç Doğru/Yanlış diye kaydedilir
            if (_bekleyenKayit > 0 || _kayitAdi != null)
              Text(
                  _bekleyenKayit > 0
                      ? 'Kaydediliyor…'
                      : 'Son kayıt: $_kayitAdi · bu ekranda $_oturumKaydi kayıt',
                  style: tema.bodySmall?.copyWith(color: Colors.green)),
            if (_dondu && _adaylar.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 12, children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: Colors.green),
                          onPressed: _gosterilen == null ? null : () => _kaydet(true),
                          icon: const Icon(Icons.check),
                          label: const Text('Doğru, kaydet'),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: Colors.red),
                          onPressed: () => _kaydet(false),
                          icon: const Icon(Icons.edit),
                          label: const Text('Yanlış, düzelt'),
                        ),
                      ]),
              ),
            const SizedBox(height: 8),
            Row(children: [
              FilledButton.icon(
                onPressed: _yeniOkuma,
                icon: const Icon(Icons.refresh),
                label: Text(_kesin != null ? 'Yeni okuma' : 'Sıfırla'),
              ),
              const SizedBox(width: 12),
              if (_kesin == null)
                OutlinedButton.icon(
                  onPressed: () => _dondu ? _surdur() : _durdur('Donduruldu; sürdürmek için ekrana dokunun'),
                  icon: Icon(_dondu ? Icons.play_arrow : Icons.pause),
                  label: Text(_dondu ? 'Devam' : 'Dondur'),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Bir okuma: sonucu, okunan kare (kopyası) ve karenin göreli netliği. Kayıt için saklanır.
class _Aday {
  final OkumaSonucu sonuc;
  final KameraKaresi kare;
  final double netlikOrani;
  _Aday(this.sonuc, this.kare, this.netlikOrani);
}

/// Önizlemenin üstüne hedef şeridi ve bulunan tamburun eğik çerçevesini çizer.
class _Cizer extends CustomPainter {
  final OkumaSonucu? s;
  final bool kesin;
  _Cizer(this.s, this.kesin);

  @override
  void paint(Canvas canvas, Size b) {
    // Hedef şerit: dışını karart, kenarlarını çiz
    final ust = b.height * _seritUst, alt = b.height * (_seritUst + _seritBoy);
    final karart = Paint()..color = Colors.black.withValues(alpha: 0.35);
    canvas.drawRect(Rect.fromLTRB(0, 0, b.width, ust), karart);
    canvas.drawRect(Rect.fromLTRB(0, alt, b.width, b.height), karart);
    canvas.drawRect(
        Rect.fromLTRB(2, ust, b.width - 2, alt),
        Paint()
          ..color = kesin ? Colors.greenAccent : Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);

    // Tambur çerçevesi (son okumanın)
    final kose = s?.kose;
    if (kose == null || s!.fotoEn == null) return;
    final ox = b.width / s!.fotoEn!, oy = b.height / s!.fotoBoy!; // kare pikseli → ekran
    final yol = Path()..moveTo(kose[0][0] * ox, kose[0][1] * oy);
    for (final k in kose.skip(1)) {
      yol.lineTo(k[0] * ox, k[1] * oy);
    }
    yol.close();
    canvas.drawPath(
        yol,
        Paint()
          ..color = s!.endeks != null ? Colors.greenAccent : Colors.orangeAccent // okunduysa yeşil
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_Cizer eski) => eski.s != s || eski.kesin != kesin;
}
