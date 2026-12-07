// Sayaç Okuyucu (deneme): telefonda, internetsiz endeks okuma.
// Fotoğraf çekilir, galeriden seçilir ya da canlı kamerada okunur; okuyucu (sayac_okuma_hatti paketi) endeksi ve
// adım sürelerini döner.
// Bu bir ölçüm/deneme uygulamasıdır; kendi uygulamanızda paketi nasıl kullanacağınızı gösterir.

import 'package:flutter/material.dart'; // Flutter'ın hazır ekran bileşenleri
import 'package:flutter/services.dart'; // ekran yönünü dik kilitlemek için
import 'package:image_picker/image_picker.dart'; // kamera ve galeri

import 'package:sayac_okuma_hatti/sayac_okuma_hatti.dart'; // SayacOkuyucu, OkumaSonucu

import 'canli_ekran.dart'; // canlı kamera okuması
import 'kayit.dart'; // okuma kayıtları (KayitPaneli)
import 'pil_olcer.dart'; // pil ölçümü (pilOlcer, PilPaneli)

void main() {
  WidgetsFlutterBinding.ensureInitialized(); // Flutter'ı hazırla
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]); // ekran hep dik (kamera döndürmesi buna göre)
  runApp(const Uygulama()); // uygulamayı başlat
}

class Uygulama extends StatelessWidget {
  const Uygulama({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sayaç Okuyucu',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true), // renk teması
      home: const AnaEkran(),
    );
  }
}

class AnaEkran extends StatefulWidget {
  const AnaEkran({super.key});

  @override
  State<AnaEkran> createState() => _AnaEkranDurumu();
}

class _AnaEkranDurumu extends State<AnaEkran> {
  SayacOkuyucu? _okuyucu; // modeller yüklenince dolar
  String? _hata; // yükleme ya da okuma hatası
  bool _calisiyor = false; // okuma sürerken true
  OkumaSonucu? _sonuc; // son okuma
  final List<OkumaSonucu> _gecmis = []; // bu oturumdaki okumalar

  @override
  void initState() {
    super.initState();
    SayacOkuyucu.yukle(seritYoloVarlik: 'assets/modeller/tambur_yolo_serit.tflite').then((o) => setState(() => _okuyucu = o), // modelleri yükle
        onError: (e) => setState(() => _hata = 'Modeller yüklenemedi: $e'));
  }

  /// Kameradan ya da galeriden fotoğraf alıp okur.
  Future<void> _fotografAl(ImageSource kaynak) async {
    final dosya = await ImagePicker().pickImage(
      source: kaynak, // kamera ya da galeri
      maxWidth: 2048, // çok büyük fotoğrafı telefon küçültsün (sahadaki fotoğraflar 576×1024)
      maxHeight: 2048,
      imageQuality: 95,
    );
    if (dosya == null) return; // kullanıcı vazgeçti
    setState(() {
      _calisiyor = true;
      _hata = null;
    });
    try {
      final sonuc = await _okuyucu!.fotografOku(await dosya.readAsBytes(), goruntuleriVer: true); // oku
      setState(() {
        _sonuc = sonuc;
        _gecmis.insert(0, sonuc); // en yenisi başta
        pilOlcer.okumaYapildi(); // ölçüm sürüyorsa okuma sayısına ekle
      });
    } catch (e) {
      setState(() => _hata = 'Okuma hatası: $e');
    } finally {
      setState(() => _calisiyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hazir = _okuyucu != null && !_calisiyor; // düğmeler basılabilir mi
    return Scaffold(
      appBar: AppBar(title: const Text('Sayaç Okuyucu (deneme)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_okuyucu == null && _hata == null)
            const ListTile(leading: CircularProgressIndicator(), title: Text('Modeller yükleniyor…')),
          if (_okuyucu != null)
            SelectableText('Modeller hazır (${_okuyucu!.yuklemeMs} ms). İnternet gerekmez.\n${_okuyucu!.bilgi}',
                style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: hazir ? () => _fotografAl(ImageSource.camera) : null,
                icon: const Icon(Icons.photo_camera),
                label: const Text('Fotoğraf çek'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: hazir ? () => _fotografAl(ImageSource.gallery) : null,
                icon: const Icon(Icons.photo_library),
                label: const Text('Galeriden seç'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: hazir
                ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CanliEkran(_okuyucu!)))
                : null,
            icon: const Icon(Icons.videocam),
            label: const Text('Canlı okuma (kamera sürekli açık)'),
          ),
          const SizedBox(height: 12),
          const PilPaneli(), // pil ölçümü: boşta / canlı mod / fotoğraf okuma karşılaştırması
          const KayitPaneli(), // okuma kayıtları: sayı ve zip paylaşımı
          if (_calisiyor) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
          if (_hata != null)
            Padding(
                padding: const EdgeInsets.all(8),
                child: SelectableText(_hata!, style: const TextStyle(color: Colors.red))), // kopyalanabilir hata
          if (_sonuc != null) _SonucKarti(_sonuc!),
          if (_gecmis.length > 1) ...[
            const SizedBox(height: 16),
            Text('Bu oturumdaki okumalar', style: Theme.of(context).textTheme.titleSmall),
            for (final g in _gecmis.skip(1))
              ListTile(
                dense: true,
                title: Text(g.endeks ?? g.durum),
                trailing: Text('${g.sureMs['Toplam']} ms'),
              ),
          ],
        ],
      ),
    );
  }
}

/// Son okumanın kartı: endeks, güvenler, adım süreleri, tambur ve kırpıntı görüntüsü.
class _SonucKarti extends StatelessWidget {
  final OkumaSonucu s;
  const _SonucKarti(this.s);

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.endeks ?? 'Okunamadı', style: tema.displaySmall), // büyük endeks
          Text(s.durum == OkumaDurumu.tamam
              ? 'OCR güveni ${(s.ocrGuven * 100).toStringAsFixed(1)} · tambur güveni ${(s.yoloGuven * 100).toStringAsFixed(1)} · YOLO ${s.yoloModeli}'
              : 'Durum: ${s.durum}'),
          if (s.fotoEn != null) Text('Fotoğraf ${s.fotoEn}×${s.fotoBoy}', style: tema.bodySmall),
          const Divider(),
          for (final e in s.sureMs.entries) // adım süreleri
            Row(children: [
              Expanded(child: Text(e.key, style: e.key == 'Toplam' ? const TextStyle(fontWeight: FontWeight.bold) : null)),
              Text('${e.value} ms'),
            ]),
          if (s.tamburPng != null) ...[
            const SizedBox(height: 12),
            Text('Tambur', style: tema.labelMedium),
            Image.memory(s.tamburPng!, gaplessPlayback: true),
          ],
          if (s.kirpintiPng != null) ...[
            const SizedBox(height: 8),
            Text('OCR\'a giden parça (kırmızının solu)', style: tema.labelMedium),
            Image.memory(s.kirpintiPng!, gaplessPlayback: true),
          ],
        ]),
      ),
    );
  }
}
