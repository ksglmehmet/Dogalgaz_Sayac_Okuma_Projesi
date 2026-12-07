package io.github.ksglmehmet.sayac_okuyucu

// Okuma kayıtları (eğitim ve test verisi toplamak için): canlı okumada
// kullanıcı "Doğru"/"Yanlış" deyince en iyi kare (JPEG), OCR'a giden parça (PNG) ve bilgiler (JSON)
// telefonun İndirilenler klasörüne yazılır: Download/SayacOkuma/. "Paylaş" bütün kayıtları tek zip yapıp
// Android'in paylaşım penceresini açar (zip belge olarak gider; fotoğraflar yeniden sıkıştırılmaz).
//
// Android 10+ (API 29) "MediaStore" ile yazar: ortak klasöre yazmak için izin gerekmez ama uygulama yalnızca
// kendi yazdığı dosyaları görür. Uygulama kaldırılırsa dosyalar kalır, yeniden kurulan uygulama onları
// göremez (sayısı sıfırdan başlar; dosyalar klasörde durur). Daha eski Android desteklenmez.
// Dart tarafı: lib/kayit.dart ("sayac_okuyucu/kayit" kanalı).

import android.content.ClipData // paylaşılan dosyaya okuma izni vermek için
import android.content.ContentValues // MediaStore'a yazılacak dosya bilgileri
import android.content.Context // içerik çözücüsüne ve etkinlik başlatmaya ulaşmak için
import android.content.Intent // paylaşım penceresi
import android.net.Uri // dosyanın MediaStore adresi
import android.os.Build // Android sürümü
import android.os.Environment // "Download" klasör adı
import android.os.Handler // sonucu ana iş parçacığına geri göndermek için
import android.os.Looper // ana iş parçacığı
import android.provider.MediaStore // ortak klasörlere yazma
import android.annotation.TargetApi // bu kod Android 10+ (API 29) ister (Android SDK'nın kendi işareti)
import io.flutter.plugin.common.BinaryMessenger // Flutter motorunun mesaj hattı
import io.flutter.plugin.common.MethodChannel // Dart ile konuşma kanalı
import java.text.SimpleDateFormat // zip adındaki tarih
import java.util.Date // şimdiki zaman
import java.util.Locale // tarih biçimi
import java.util.concurrent.Executors // arka plan iş parçacığı
import java.util.zip.ZipEntry // zip içindeki bir dosya
import java.util.zip.ZipOutputStream // zip yazıcı

@TargetApi(29) // MediaStore.Downloads Android 10'da geldi; çağıran sürümü denetler
object Kayit {
    private const val ALT_KLASOR = "SayacOkuma" // Download altındaki klasör
    private val YOL = Environment.DIRECTORY_DOWNLOADS + "/" + ALT_KLASOR + "/" // MediaStore'daki göreli yol
    private val arkaPlan = Executors.newSingleThreadExecutor() // dosya işleri burada (ekran donmasın)
    private val anaIs = Handler(Looper.getMainLooper()) // cevap ana iş parçacığından verilmeli

    /** Kanalı kurar (motor kurulurken bir kez; SayacUygulamasi.kt). */
    fun kanaliKur(mesajHatti: BinaryMessenger, baglam: Context) {
        val kanal = MethodChannel(mesajHatti, "sayac_okuyucu/kayit") // Dart'taki adla aynı
        kanal.setMethodCallHandler { cagri, sonuc ->
            arkaPlan.execute {
                try {
                    val cevap: Any = when (cagri.method) {
                        "yaz" -> yaz(baglam, cagri.argument<String>("ad")!!, cagri.argument<ByteArray>("bayt")!!,
                            cagri.argument<String>("tur")!!)
                        "say" -> dosyalar(baglam).count { it.second.endsWith(".json") } // kayıt sayısı = JSON sayısı
                        "paylas" -> paylas(baglam)
                        "cihaz" -> "${Build.MANUFACTURER} ${Build.MODEL} (Android ${Build.VERSION.RELEASE})"
                        else -> throw IllegalArgumentException("bilinmeyen: ${cagri.method}")
                    }
                    anaIs.post { sonuc.success(cevap) } // başarılı cevap
                } catch (e: Exception) {
                    anaIs.post { sonuc.error("kayit", e.message ?: e.toString(), null) } // hata
                }
            }
        }
    }

    /** [bayt]'ı Download/SayacOkuma/[ad] olarak yazar; ekranda gösterilecek yolu döner. */
    private fun yaz(baglam: Context, ad: String, bayt: ByteArray, tur: String): String {
        val cozucu = baglam.contentResolver // MediaStore'a erişim
        val bilgi = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, ad) // dosya adı
            put(MediaStore.Downloads.MIME_TYPE, tur) // dosya türü (image/jpeg, image/png, application/json)
            put(MediaStore.Downloads.RELATIVE_PATH, YOL) // Download/SayacOkuma/
            put(MediaStore.Downloads.IS_PENDING, 1) // yazma bitene kadar başka uygulamalar görmesin
        }
        val adres = cozucu.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, bilgi)
            ?: throw IllegalStateException("dosya oluşturulamadı: $ad")
        cozucu.openOutputStream(adres)!!.use { it.write(bayt) } // içeriği yaz
        bilgi.clear()
        bilgi.put(MediaStore.Downloads.IS_PENDING, 0) // yazma bitti: görünür olsun
        cozucu.update(adres, bilgi, null, null)
        return YOL + ad
    }

    /** Bu uygulamanın Download/SayacOkuma/ klasörüne yazdığı dosyalar: (adres, ad). */
    private fun dosyalar(baglam: Context): List<Pair<Uri, String>> {
        val liste = mutableListOf<Pair<Uri, String>>()
        val sutunlar = arrayOf(MediaStore.Downloads._ID, MediaStore.Downloads.DISPLAY_NAME) // kimlik ve ad
        baglam.contentResolver.query(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI, sutunlar,
            "${MediaStore.Downloads.RELATIVE_PATH} = ?", arrayOf(YOL), // yalnızca bu klasör
            null,
        )?.use { imlec ->
            val kimlikSutunu = imlec.getColumnIndexOrThrow(MediaStore.Downloads._ID)
            val adSutunu = imlec.getColumnIndexOrThrow(MediaStore.Downloads.DISPLAY_NAME)
            while (imlec.moveToNext()) {
                val adres = Uri.withAppendedPath(MediaStore.Downloads.EXTERNAL_CONTENT_URI, imlec.getLong(kimlikSutunu).toString())
                liste.add(adres to imlec.getString(adSutunu))
            }
        }
        return liste
    }

    /**
     * Bütün kayıtları Download/SayacOkuma_<tarih>.zip olarak toplar ve paylaşım penceresini açar.
     * Döner: zip'in adı, içindeki dosya sayısı ve boyu (bayt).
     */
    private fun paylas(baglam: Context): Map<String, Any> {
        val liste = dosyalar(baglam)
        if (liste.isEmpty()) throw IllegalStateException("Henüz kayıt yok")
        val ad = "SayacOkuma_" + SimpleDateFormat("yyyyMMdd-HHmmss", Locale.ROOT).format(Date()) + ".zip"
        val cozucu = baglam.contentResolver
        val bilgi = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, ad)
            put(MediaStore.Downloads.MIME_TYPE, "application/zip")
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/") // kayıtların yanına değil, Download'a
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val zipAdresi = cozucu.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, bilgi)
            ?: throw IllegalStateException("zip oluşturulamadı")
        ZipOutputStream(cozucu.openOutputStream(zipAdresi)!!).use { zip ->
            for ((adres, dosyaAdi) in liste) {
                zip.putNextEntry(ZipEntry("$ALT_KLASOR/$dosyaAdi")) // zip içinde SayacOkuma/ klasörü
                cozucu.openInputStream(adres)!!.use { it.copyTo(zip) } // dosyayı zip'e kopyala
                zip.closeEntry()
            }
        }
        bilgi.clear()
        bilgi.put(MediaStore.Downloads.IS_PENDING, 0)
        cozucu.update(zipAdresi, bilgi, null, null)
        var boy = 0L // zip'in boyu (ekranda göstermek için)
        cozucu.openFileDescriptor(zipAdresi, "r")?.use { boy = it.statSize }

        // Paylaşım penceresi: e-posta, Drive, mesajlaşma... Alan uygulamaya zip'i okuma izni verilir.
        val gonder = Intent(Intent.ACTION_SEND).apply {
            type = "application/zip"
            putExtra(Intent.EXTRA_STREAM, zipAdresi)
            clipData = ClipData.newRawUri(ad, zipAdresi) // izin seçim penceresinden geçsin diye
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val secim = Intent.createChooser(gonder, "Kayıtları gönder").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) // uygulama bağlamından başlatıldığı için
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        anaIs.post { baglam.startActivity(secim) } // pencere ana iş parçacığından açılır
        return mapOf("ad" to ad, "dosya" to liste.size, "bayt" to boy)
    }
}
