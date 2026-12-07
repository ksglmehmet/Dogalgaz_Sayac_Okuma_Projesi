package io.github.ksglmehmet.sayac_okuma_hatti

// Eklentinin Android tarafı: Flutter motoru kurulurken otomatik çağrılır (GeneratedPluginRegistrant).
// Yalnızca Kodek kanalını ("sayac_okuma_hatti/kodek") kurar ve motor kapanınca kaldırır.

import io.flutter.embedding.engine.plugins.FlutterPlugin // Flutter eklenti arayüzü
import io.flutter.plugin.common.MethodChannel // Dart ile konuşma kanalı

class SayacOkumaHattiPlugin : FlutterPlugin {
    private var kanal: MethodChannel? = null // kurulan kanal (kapanışta kaldırmak için)

    override fun onAttachedToEngine(baglanti: FlutterPlugin.FlutterPluginBinding) {
        kanal = Kodek.kaydet(baglanti.binaryMessenger, baglanti.applicationContext) // JPEG + titreşim kanalı
    }

    override fun onDetachedFromEngine(baglanti: FlutterPlugin.FlutterPluginBinding) {
        kanal?.setMethodCallHandler(null) // motor kapandı: kanalı bırak
        kanal = null
    }
}
