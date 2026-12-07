// Pil ölçümü: saniyede bir pilden çekilen akımı okur; ortalama akımı, harcanan enerjiyi (mAh) ve okuma başına
// enerjiyi hesaplar. Amaç: canlı mod, fotoğraf okuma ve boşta beklemenin pile maliyetini sayıyla
// karşılaştırmak; iyileştirmeleri tahminle değil ölçümle seçmek.
//
// Ölçüm sırasında şarj kablosu takılı olmamalı (takılıyken pilden akım çekilmez). Ekran parlaklığı sabit
// tutulmalı: ekran da pilin büyük tüketicisidir.

import 'dart:async'; // Timer: saniyede bir örnek

import 'package:flutter/material.dart'; // ekran bileşenleri
import 'package:sayac_okuma_hatti/sayac_okuma_hatti.dart'; // pilDurumu, PilDurumu

/// Uygulama boyunca tek ölçer (ana ekran ve canlı ekran aynı ölçümü görür).
final pilOlcer = PilOlcer();

class PilOlcer extends ChangeNotifier {
  Timer? _zamanlayici; // saniyede bir örnek alan zamanlayıcı
  PilDurumu? son; // son örnek
  int ornek = 0; // alınan örnek sayısı
  double _toplamMa = 0; // örneklerin akım toplamı (ortalama için)
  double mAh = 0; // harcanan yük (mA × saat)
  int okuma = 0; // ölçüm süresince yapılan okuma sayısı
  bool sarjdaOrnekVar = false; // ölçüm sırasında şarj takılı mıydı (ölçüm geçersiz)

  bool get calisiyor => _zamanlayici != null; // ölçüm sürüyor mu
  double get ortalamaMa => ornek == 0 ? 0 : _toplamMa / ornek; // ortalama akım
  double? get okumaBasinaMah => okuma == 0 ? null : mAh / okuma; // okuma başına yük

  /// Ölçümü sıfırdan başlatır.
  void baslat() {
    sifirla();
    _zamanlayici = Timer.periodic(const Duration(seconds: 1), (_) => _ornekAl()); // saniyede bir
    _ornekAl(); // ilk örneği hemen al
  }

  /// Ölçümü durdurur (sonuçlar ekranda kalır).
  void durdur() {
    _zamanlayici?.cancel();
    _zamanlayici = null;
    notifyListeners();
  }

  /// Sonuçları sıfırlar.
  void sifirla() {
    _zamanlayici?.cancel();
    _zamanlayici = null;
    son = null;
    ornek = 0;
    _toplamMa = 0;
    mAh = 0;
    okuma = 0;
    sarjdaOrnekVar = false;
    notifyListeners();
  }

  /// Bir okuma yapıldığında ekranlar çağırır (okuma başına enerji için).
  void okumaYapildi() {
    if (!calisiyor) return;
    okuma++;
    notifyListeners();
  }

  Future<void> _ornekAl() async {
    final p = await pilDurumu(); // anlık pil durumu
    if (p == null || !calisiyor) return;
    son = p;
    ornek++;
    _toplamMa += p.akimMa;
    mAh += p.akimMa / 3600; // 1 saniyelik yük: mA × (1/3600) saat
    if (p.sarjda) sarjdaOrnekVar = true; // şarj takılıyken alınan örnek ölçümü bozar
    notifyListeners();
  }
}

/// Ana ekrandaki ölçüm kartı: başlat/durdur, anlık ve ortalama akım, harcanan enerji, okuma başına enerji.
class PilPaneli extends StatelessWidget {
  const PilPaneli({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pilOlcer,
      builder: (context, _) {
        final o = pilOlcer;
        final tema = Theme.of(context).textTheme;
        final sure = o.ornek; // saniye (saniyede bir örnek)
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('Pil ölçümü', style: tema.titleSmall),
                const Spacer(),
                if (o.calisiyor)
                  OutlinedButton(onPressed: o.durdur, child: const Text('Durdur'))
                else
                  FilledButton.tonal(onPressed: o.baslat, child: const Text('Başlat')),
                const SizedBox(width: 8),
                TextButton(onPressed: o.sifirla, child: const Text('Sıfırla')),
              ]),
              if (o.son == null)
                Text('Şarj kablosunu çıkarın, ekran parlaklığını sabit tutun, sonra Başlat.', style: tema.bodySmall)
              else ...[
                SelectableText(
                  'Anlık ${o.son!.akimMa.toStringAsFixed(0)} mA · ortalama ${o.ortalamaMa.toStringAsFixed(0)} mA'
                  ' (${(o.ortalamaMa * o.son!.gerilimMv / 1000).toStringAsFixed(0)} mW)\n'
                  'Süre ${sure ~/ 60} dk ${sure % 60} sn · harcanan ${o.mAh.toStringAsFixed(2)} mAh · pil %${o.son!.yuzde}\n'
                  'Okuma ${o.okuma}${o.okumaBasinaMah != null ? ' · okuma başına ${o.okumaBasinaMah!.toStringAsFixed(3)} mAh' : ''}',
                  style: tema.bodySmall,
                ),
                if (o.sarjdaOrnekVar)
                  const Text('Şarj takılıydı: bu ölçüm geçersiz.', style: TextStyle(color: Colors.red)),
              ],
            ]),
          ),
        );
      },
    );
  }
}
