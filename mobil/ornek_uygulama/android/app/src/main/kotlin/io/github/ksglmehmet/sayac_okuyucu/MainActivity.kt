package io.github.ksglmehmet.sayac_okuyucu

// Ekran (Activity): kendi Flutter motorunu kurmaz, SayacUygulamasi'nın önbellekteki motorunu kullanır.
// Böylece Android ekranı kapatıp yeniden kursa da Dart tarafı (yüklü modeller) yaşamaya devam eder.
// JPEG ve titreşim kanalı sayac_okuma_hatti paketinde (eklenti kendini kaydeder).

import android.content.Intent // uygulamayı açan istek
import android.os.Bundle // ekran durumu
import io.flutter.embedding.android.FlutterActivity // Flutter ekranı

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Uygulama zaten açık bir görevdeyken simgeden ikinci kez başlatıldıysa yenisini kurma, var olana dön
        // (yükleyiciden ya da bir mesajlaşma uygulamasından "Aç" ile başlatılan uygulamalarda bilinen Android davranışı).
        if (!isTaskRoot && intent?.hasCategory(Intent.CATEGORY_LAUNCHER) == true && intent?.action == Intent.ACTION_MAIN) {
            finish()
        }
    }

    override fun getCachedEngineId(): String = SayacUygulamasi.MOTOR // önbellekteki motoru kullan

    override fun shouldDestroyEngineWithHost(): Boolean = false // ekran kapanınca motor ölmesin
}
