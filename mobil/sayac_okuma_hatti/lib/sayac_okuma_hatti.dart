/// Sayaç okuma hattı: doğalgaz sayacının fotoğrafından ya da canlı kamera karesinden endeksi cihazda,
/// internetsiz okur. Kullanım: README.md; hattın anlatımı: doc/HAT.md; modeller: doc/MODELLER.md.
///
/// ```dart
/// final okuyucu = await SayacOkuyucu.yukle(); // uygulama açılırken bir kez (GPU'da birkaç saniye)
/// final sonuc = await okuyucu.fotografOku(jpegBaytlari);
/// if (sonuc.durum == OkumaDurumu.tamam) print(sonuc.endeks);
/// ```
library;

export 'src/hat/yuv.dart' show KameraKaresi, netlik; // canlı kamera karesi ve netlik ölçüsü
export 'src/okuyucu.dart' show SayacOkuyucu, OkumaSonucu, OkumaDurumu; // okuyucu ve sonucu
export 'src/yerel_kodek.dart'
    show titret, pilDurumu, PilDurumu, kareyiJpegYap; // isteğe bağlı: titreşim, pil ölçümü, kareyi saklama
