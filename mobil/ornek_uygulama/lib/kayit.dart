// Okuma kayıtları: eğitim ve test verisi toplamak.
//
// Canlı okumada kullanıcı sonucu "Doğru" ya da "Yanlış" diye işaretler; yanlışsa doğru endeksi yazar.
// Her kayıt telefonun İndirilenler klasörüne (Download/SayacOkuma/) üç dosya yazar; dosya adı DOĞRU endeksle
// başlar:
//   <doğru endeks>_<tarih-saat>_<dogru|yanlis>.jpg       en iyi kare (bütün dik kare, JPEG 95)
//   <doğru endeks>_<tarih-saat>_<dogru|yanlis>_ocr.png   OCR'a giden parça (kırmızının solu)
//   <doğru endeks>_<tarih-saat>_<dogru|yanlis>.json      bilgiler (okunan endeks, güvenler, tambur köşeleri...)
// Böylece elle doğrulanmış endeksi olan fotoğraflar birikir; yanlışlar hata incelemesine ve eğitime girer.
//
// Bilgisayara aktarma: ana ekrandaki "Kayıtları paylaş" bütün kayıtları tek zip yapar ve paylaşım penceresini
// açar. Bilgisayarda: araclar/telefon_kayitlari.py.
// Android tarafı: android/.../Kayit.kt ("sayac_okuyucu/kayit" kanalı; Android 10+).

import 'dart:convert'; // JSON

import 'package:flutter/material.dart'; // ekran bileşenleri
import 'package:flutter/services.dart'; // MethodChannel, rakam süzgeci
import 'package:sayac_okuma_hatti/sayac_okuma_hatti.dart'; // OkumaSonucu, KameraKaresi, kareyiJpegYap

const _kanal = MethodChannel('sayac_okuyucu/kayit'); // Kayit.kt'deki adla aynı

/// Kayıt sayısı değişince ana ekrandaki kart yenilensin diye.
final kayitSayisi = ValueNotifier<int?>(null);

/// Kayıt sayısını Android'den okur (Download/SayacOkuma/ içindeki JSON sayısı).
Future<void> kayitSayisiniYenile() async {
  try {
    kayitSayisi.value = await _kanal.invokeMethod<int>('say');
  } catch (_) {
    kayitSayisi.value = null; // Android 10'dan eski ya da okunamadı
  }
}

String? _cihaz; // telefonun markası, modeli, Android sürümü (bir kez sorulur)

/// Bir okumayı kaydeder. Döner: telefondaki yol (ör. Download/SayacOkuma/01234_…_dogru.jpg).
///   [sonuc]: kaydedilen karenin okuma sonucu; [kare]: o kare; [dogruEndeks]: doğrulanmış endeks;
///   [gosterilen]: ekranda kullanıcıya gösterilen sonuç (kesinleşmiş ya da son okuma);
///   [sonOkumalar]: oylamadaki son okumalar; [ek]: kare hızı, fener, netlik gibi ek bilgiler.
Future<String> okumayiKaydet({
  required OkumaSonucu sonuc,
  required KameraKaresi kare,
  required String dogruEndeks,
  required String? gosterilen,
  required bool kesinlesti,
  required List<String?> sonOkumalar,
  Map<String, Object?> ek = const {},
}) async {
  final dogru = dogruEndeks == gosterilen; // kullanıcı gösterileni onayladıysa doğru
  final simdi = DateTime.now();
  String iki(int x) => x.toString().padLeft(2, '0'); // 7 → "07"
  final zaman = '${simdi.year}${iki(simdi.month)}${iki(simdi.day)}-${iki(simdi.hour)}${iki(simdi.minute)}${iki(simdi.second)}';
  final ad = '${dogruEndeks}_${zaman}_${dogru ? 'dogru' : 'yanlis'}'; // dosya adı: doğru endeksle başlar
  _cihaz ??= await _kanal.invokeMethod<String>('cihaz');

  final jpeg = await kareyiJpegYap(kare); // bütün dik kare, JPEG 95
  final yol = await _kanal.invokeMethod<String>('yaz', {'ad': '$ad.jpg', 'bayt': jpeg, 'tur': 'image/jpeg'});
  final parca = sonuc.kirpintiPng; // OCR'a giden parça (tambur bulunamadıysa yok)
  if (parca != null) {
    await _kanal.invokeMethod('yaz', {'ad': '${ad}_ocr.png', 'bayt': parca, 'tur': 'image/png'});
  }
  final bilgi = <String, Object?>{
    'kayit_surumu': 1, // bu JSON biçiminin sürümü (alanlar değişirse artar)
    'foto': '$ad.jpg',
    'ocr_parcasi': parca != null ? '${ad}_ocr.png' : null,
    'zaman': simdi.toIso8601String(),
    'dogru_endeks': dogruEndeks, // kullanıcının doğruladığı ya da yazdığı
    'sonuc': dogru ? 'dogru' : 'yanlis',
    'gosterilen_endeks': gosterilen, // ekrandaki sonuç (kesinleşmiş ya da son okuma)
    'kesinlesti': kesinlesti, // 5 okumanın 3'ü aynı mıydı
    'kare_endeksi': sonuc.endeks, // bu karenin okunuşu
    'kare_durumu': sonuc.durum,
    'ocr_guven': sonuc.ocrGuven,
    'tambur_guven': sonuc.yoloGuven,
    'tambur_koseleri': sonuc.kose, // 4 köşe, fotoğraf pikselinde (YOLO etiketi için taslak; elle kontrol edilmeli)
    'foto_en': sonuc.fotoEn,
    'foto_boy': sonuc.fotoBoy,
    'son_okumalar': sonOkumalar,
    'yolo': sonuc.yoloModeli,
    'sure_ms': sonuc.sureMs,
    'cihaz': _cihaz,
    ...ek,
  };
  const girinti = JsonEncoder.withIndent('  '); // okunaklı JSON
  await _kanal.invokeMethod('yaz', {
    'ad': '$ad.json',
    'bayt': Uint8List.fromList(utf8.encode(girinti.convert(bilgi))),
    'tur': 'application/json',
  });
  await kayitSayisiniYenile();
  return yol!;
}

/// "Yanlış" penceresi: doğru endeksi sorar ([oneri] hazır yazılı gelir). İptalde null.
Future<String?> dogruEndeksiSor(BuildContext context, String? oneri) {
  final yazi = TextEditingController(text: oneri ?? '');
  return showDialog<String>(
    context: context,
    builder: (context) {
      String? hata; // geçersiz girişte gösterilen uyarı
      return StatefulBuilder(builder: (context, yenile) {
        void tamam() {
          final e = yazi.text.trim();
          if (e.length < 4 || e.length > 8) {
            yenile(() => hata = '4–8 rakam olmalı (G4: 5, G16: 6–7)');
            return;
          }
          Navigator.pop(context, e);
        }

        return AlertDialog(
          title: const Text('Doğru endeks'),
          content: TextField(
            controller: yazi,
            autofocus: true,
            keyboardType: TextInputType.number, // rakam klavyesi
            inputFormatters: [FilteringTextInputFormatter.digitsOnly], // yalnızca rakam
            maxLength: 8,
            decoration: InputDecoration(
              helperText: 'Kırmızı alanın solundaki bütün rakamlar, baştaki sıfırlar dahil',
              helperMaxLines: 2,
              errorText: hata,
            ),
            onSubmitted: (_) => tamam(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
            FilledButton(onPressed: tamam, child: const Text('Kaydet')),
          ],
        );
      });
    },
  );
}

/// Ana ekrandaki kart: kayıt sayısı ve "Kayıtları paylaş" (zip → e-posta, Drive, mesajlaşma).
class KayitPaneli extends StatefulWidget {
  const KayitPaneli({super.key});

  @override
  State<KayitPaneli> createState() => _KayitPaneliDurumu();
}

class _KayitPaneliDurumu extends State<KayitPaneli> {
  bool _paylasiliyor = false; // zip hazırlanıyor
  String? _mesaj; // son paylaşımın sonucu ya da hata

  @override
  void initState() {
    super.initState();
    kayitSayisiniYenile();
  }

  Future<void> _paylas() async {
    setState(() {
      _paylasiliyor = true;
      _mesaj = null;
    });
    try {
      final c = (await _kanal.invokeMethod<Map>('paylas'))!;
      final mb = (c['bayt'] as int) / 1024 / 1024;
      _mesaj = 'Download/${c['ad']} (${c['dosya']} dosya, ${mb.toStringAsFixed(1)} MB)';
    } on PlatformException catch (e) {
      _mesaj = e.message;
    } catch (e) {
      _mesaj = '$e';
    }
    if (mounted) setState(() => _paylasiliyor = false);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context).textTheme;
    return ValueListenableBuilder<int?>(
      valueListenable: kayitSayisi,
      builder: (context, sayi, _) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Okuma kayıtları: ${sayi ?? '-'}', style: tema.titleSmall)),
              FilledButton.tonalIcon(
                onPressed: _paylasiliyor || (sayi ?? 0) == 0 ? null : _paylas,
                icon: _paylasiliyor
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.share),
                label: const Text('Paylaş (zip)'),
              ),
            ]),
            Text(
                sayi == null
                    ? 'Kayıt için Android 10 ve üstü gerekir.'
                    : 'Canlı okumada Doğru/Yanlış ile kaydedilir: Download/SayacOkuma/. '
                        'Paylaş hepsini tek zip yapar; fotoğraflar yeniden sıkıştırılmaz.',
                style: tema.bodySmall),
            if (_mesaj != null) SelectableText(_mesaj!, style: tema.bodySmall),
          ]),
        ),
      ),
    );
  }
}
