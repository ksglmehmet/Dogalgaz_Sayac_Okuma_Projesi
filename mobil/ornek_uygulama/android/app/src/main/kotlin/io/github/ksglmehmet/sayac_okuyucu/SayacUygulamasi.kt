package io.github.ksglmehmet.sayac_okuyucu

// Uygulama sınıfı: Flutter motorunu (Dart kodu + yüklenen modeller) ekrandan (Activity) bağımsız tutar.
//
// Sorun: ana ekrana gidip uygulamaya dönünce modeller baştan yükleniyordu.
// Android, arka plandaki ekranı kapatıp yeniden kurabiliyor; Flutter motoru ekrana bağlıysa onunla birlikte
// ölür. Burada motor uygulama açılırken bir kez kurulur ve önbelleğe konur; ekran her kurulduğunda aynı
// motoru kullanır. Süreç tamamen öldürülürse (bellek darlığı) motor da gider; o durumu bu çözüm kapsamaz.

import android.app.Application // uygulamanın kendisi (süreç boyunca yaşar)
import android.os.Build // Android sürümü
import io.flutter.embedding.engine.FlutterEngine // Flutter motoru
import io.flutter.embedding.engine.FlutterEngineCache // motor önbelleği
import io.flutter.embedding.engine.dart.DartExecutor // Dart'ın main() fonksiyonunu çalıştırmak için

class SayacUygulamasi : Application() {
    companion object {
        const val MOTOR = "sayac_motoru" // önbellekteki motorun adı
    }

    override fun onCreate() {
        super.onCreate()
        val motor = FlutterEngine(this) // eklentiler (sayac_okuma_hatti, kamera, LiteRT...) otomatik kaydolur
        if (Build.VERSION.SDK_INT >= 29) { // okuma kayıtları Android 10+ ister (Kayit.kt)
            Kayit.kanaliKur(motor.dartExecutor.binaryMessenger, this)
        }
        motor.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault()) // Dart main()
        FlutterEngineCache.getInstance().put(MOTOR, motor) // ekran buradan alacak
    }
}
