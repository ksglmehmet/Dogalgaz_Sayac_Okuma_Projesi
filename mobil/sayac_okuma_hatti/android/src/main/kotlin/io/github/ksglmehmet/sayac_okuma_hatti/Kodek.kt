package io.github.ksglmehmet.sayac_okuma_hatti

// JPEG açma ve JPEG 95 sıkıştırma işlerini Android'in kendi kütüphanesine (libjpeg-turbo) yaptırır.
// Sunucudaki Python hattı da (PIL, OpenCV) libjpeg-turbo kullanır; böylece telefondaki pikseller
// sunucudakine yakın olur. Saf Dart JPEG sıkıştırıcısı ölçümde 834 fotoğrafta 5 okumayı bozdu.
// Dart tarafı bu işleri "sayac_okuma_hatti/kodek" kanalıyla çağırır (lib/src/yerel_kodek.dart).
// Kanalı eklenti sınıfı (SayacOkumaHattiPlugin.kt) kurar; uygulamanın bir şey yapması gerekmez.

import android.content.Context // titreşim ve pil servislerine ulaşmak için
import android.content.Intent // pil durumu yayını
import android.content.IntentFilter // pil durumu yayınını okumak için
import android.graphics.Bitmap // bellekteki görüntü
import android.graphics.BitmapFactory // JPEG/PNG çözücü
import android.graphics.Matrix // döndürme/aynalama matrisi
import android.media.ExifInterface // fotoğrafın yön bilgisi (EXIF)
import android.os.BatteryManager // pil akımı, yüzdesi, gerilimi
import android.os.Build // Android sürümü
import android.os.Handler // sonucu ana iş parçacığına geri göndermek için
import android.os.Looper // ana iş parçacığı
import android.os.VibrationEffect // titreşim biçimi (Android 8+)
import android.os.Vibrator // titreşim motoru
import android.os.VibratorManager // titreşim yöneticisi (Android 12+)
import io.flutter.plugin.common.BinaryMessenger // Flutter motorunun mesaj hattı
import io.flutter.plugin.common.MethodChannel // Dart ile konuşma kanalı
import java.io.ByteArrayInputStream // baytları akış gibi okumak için
import java.io.ByteArrayOutputStream // JPEG baytlarını toplamak için
import java.util.concurrent.Executors // arka plan iş parçacığı

object Kodek {
    private val arkaPlan = Executors.newSingleThreadExecutor() // ağır işler burada (ekran donmasın)
    private val anaIs = Handler(Looper.getMainLooper()) // cevap ana iş parçacığından verilmeli

    /** Kanalı kurar (her Flutter motoru için bir kez). [baglam]: titreşim servisine ulaşmak için. */
    fun kaydet(mesajHatti: BinaryMessenger, baglam: Context): MethodChannel {
        val kanal = MethodChannel(mesajHatti, "sayac_okuma_hatti/kodek") // Dart'taki adla aynı
        kanal.setMethodCallHandler { cagri, sonuc ->
            if (cagri.method == "titret" || cagri.method == "pil") { // hafif işler: arka plana gerek yok
                try {
                    if (cagri.method == "titret") {
                        titret(baglam, cagri.argument<Int>("ms") ?: 200)
                        sonuc.success(null)
                    } else {
                        sonuc.success(pil(baglam))
                    }
                } catch (e: Exception) {
                    sonuc.error(cagri.method, e.toString(), null)
                }
                return@setMethodCallHandler
            }
            arkaPlan.execute {
                try {
                    val cevap: Any = when (cagri.method) {
                        "fotografAc" -> fotografAc(cagri.argument<ByteArray>("bayt")!!)
                        "jpegGidisDonus" -> jpegGidisDonus(
                            cagri.argument<ByteArray>("rgb")!!, cagri.argument<Int>("en")!!, cagri.argument<Int>("boy")!!)
                        "jpegKodla" -> jpegKodla( // kareyi kaydetmek için: yalnızca JPEG baytları döner
                            cagri.argument<ByteArray>("rgb")!!, cagri.argument<Int>("en")!!, cagri.argument<Int>("boy")!!,
                            cagri.argument<Int>("kalite") ?: 95)
                        else -> throw IllegalArgumentException("bilinmeyen: ${cagri.method}")
                    }
                    anaIs.post { sonuc.success(cevap) } // başarılı cevap
                } catch (e: Exception) {
                    anaIs.post { sonuc.error("kodek", e.toString(), null) } // hata
                }
            }
        }
        return kanal
    }

    /**
     * Telefonu [ms] milisaniye titretir. Flutter'ın HapticFeedback'i telefonun "dokunsal geri bildirim"
     * ayarına bağlı olduğundan denenen bir telefonda titretmedi; burada titreşim
     * servisi doğrudan çağrılır (izin: AndroidManifest.xml'de VIBRATE).
     */
    private fun titret(baglam: Context, ms: Int) {
        val titresim: Vibrator = if (Build.VERSION.SDK_INT >= 31) { // Android 12+: VibratorManager
            (baglam.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            baglam.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator // eski Android
        }
        if (!titresim.hasVibrator()) return // titreşim motoru yok (ör. bazı el terminalleri)
        if (Build.VERSION.SDK_INT >= 26) { // Android 8+: VibrationEffect
            titresim.vibrate(VibrationEffect.createOneShot(ms.toLong(), VibrationEffect.DEFAULT_AMPLITUDE))
        } else {
            @Suppress("DEPRECATION")
            titresim.vibrate(ms.toLong()) // eski Android
        }
    }

    /**
     * Pilin anlık durumu (ölçüm için). "akim": pilden çekilen anlık akım, ham değer; Android µA ister ama bazı
     * üreticiler mA verir ve işaret (eksi = boşalma) üreticiye göre değişir; Dart tarafı düzeltir.
     * "gerilim": mV, "yuzde": %, "sarjda": şarj kablosu takılı mı (takılıyken akım ölçümü anlamsızdır).
     */
    private fun pil(baglam: Context): Map<String, Any> {
        val pm = baglam.getSystemService(Context.BATTERY_SERVICE) as BatteryManager // pil yöneticisi
        val akim = pm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW) // anlık akım (ham)
        val yuzde = pm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) // doluluk %
        val yayin = baglam.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) // son pil yayını
        val gerilim = yayin?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, 0) ?: 0 // mV
        val takili = (yayin?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0 // kablo/şarj aleti takılı mı
        return mapOf("akim" to akim, "gerilim" to gerilim, "yuzde" to yuzde, "sarjda" to takili)
    }

    /** JPEG'i açar, EXIF yönünü uygular (PIL'in exif_transpose'u gibi), RGB baytlarını döner. */
    private fun fotografAc(bayt: ByteArray): Map<String, Any> {
        val secenek = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 } // 8 bit RGBA
        var bmp = BitmapFactory.decodeByteArray(bayt, 0, bayt.size, secenek)
            ?: throw IllegalArgumentException("fotoğraf açılamadı")
        val yon = ExifInterface(ByteArrayInputStream(bayt))
            .getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) // EXIF yönü
        val m = Matrix() // yöne göre döndür/aynala (EXIF standardındaki 8 durum)
        when (yon) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.setScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { m.setRotate(90f); m.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_90 -> m.setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> { m.setRotate(-90f); m.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_270 -> m.setRotate(-90f)
        }
        if (!m.isIdentity) {
            bmp = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, false) // kayıpsız döndürme
        }
        return mapOf("en" to bmp.width, "boy" to bmp.height, "rgb" to rgbBaytlari(bmp))
    }

    /** RGB görüntüyü JPEG 95 (Android'in kodlayıcısı) yapıp geri açar; RGB baytlarını döner. */
    private fun jpegGidisDonus(rgb: ByteArray, en: Int, boy: Int): Map<String, Any> {
        val jpg = jpegKodla(rgb, en, boy, 95) // JPEG kalite 95 (sunucudaki gibi)
        val geri = BitmapFactory.decodeByteArray(jpg, 0, jpg.size) // geri aç
        return mapOf("en" to geri.width, "boy" to geri.height, "rgb" to rgbBaytlari(geri))
    }

    /** RGB görüntüyü Android'in kodlayıcısıyla [kalite] kalitede JPEG yapar; JPEG baytlarını döner. */
    private fun jpegKodla(rgb: ByteArray, en: Int, boy: Int, kalite: Int): ByteArray {
        val pikseller = IntArray(en * boy) // Android'in piksel biçimi: 0xAARRGGBB
        for (i in 0 until en * boy) {
            val r = rgb[i * 3].toInt() and 0xFF
            val g = rgb[i * 3 + 1].toInt() and 0xFF
            val b = rgb[i * 3 + 2].toInt() and 0xFF
            pikseller[i] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b // opak piksel
        }
        val bmp = Bitmap.createBitmap(pikseller, en, boy, Bitmap.Config.ARGB_8888) // bellekte görüntü
        val akis = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, kalite, akis) // JPEG sıkıştırma
        return akis.toByteArray()
    }

    /** Bitmap'i satır satır RGB baytlarına çevirir (Dart'taki Goruntu biçimi). */
    private fun rgbBaytlari(bmp: Bitmap): ByteArray {
        val en = bmp.width
        val boy = bmp.height
        val pikseller = IntArray(en * boy)
        bmp.getPixels(pikseller, 0, en, 0, 0, en, boy) // bütün pikseller
        val cikti = ByteArray(en * boy * 3)
        for (i in 0 until en * boy) {
            val p = pikseller[i]
            cikti[i * 3] = (p shr 16 and 0xFF).toByte() // kırmızı
            cikti[i * 3 + 1] = (p shr 8 and 0xFF).toByte() // yeşil
            cikti[i * 3 + 2] = (p and 0xFF).toByte() // mavi
        }
        return cikti
    }
}
