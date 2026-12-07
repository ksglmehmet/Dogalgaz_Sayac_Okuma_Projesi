// LiteRT'nin (TFLite) kendi hata mesajlarını yakalar.
//
// tflite_flutter bir hata olunca yalnızca "Bad state: failed precondition" der; asıl neden LiteRT'nin
// Android kayıt dosyasına (logcat) yazılır, telefonda onu göremeyiz. Burada LiteRT'ye kendi "hata
// bildiricimizi" veririz: LiteRT bir hata yazmak istediğinde bu fonksiyonu çağırır, biz mesajı saklarız
// ve ekranda gösteririz.

import 'dart:ffi'; // C fonksiyonlarını Dart'tan çağırmak (FFI)

import 'package:ffi/ffi.dart'; // Utf8 metin, calloc bellek
import 'package:tflite_flutter/tflite_flutter.dart'; // InterpreterOptions

// C imzaları: bildirici (user_data, biçim metni, değişken argümanlar)
typedef _BildiriciC = Void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>);
typedef _KurC = Void Function(Pointer<Void>, Pointer<NativeFunction<_BildiriciC>>, Pointer<Void>);
typedef _KurD = void Function(Pointer<Void>, Pointer<NativeFunction<_BildiriciC>>, Pointer<Void>);
// libc vsnprintf: biçim metnini argümanlarla doldurur (ör. "opcode '%s'" → "opcode 'COS'")
typedef _VsnC = Int32 Function(Pointer<Utf8>, Size, Pointer<Utf8>, Pointer<Void>);
typedef _VsnD = int Function(Pointer<Utf8>, int, Pointer<Utf8>, Pointer<Void>);

class LiteRtHatalari {
  static final List<String> mesajlar = []; // yakalanan mesajlar
  static NativeCallable<_BildiriciC>? _geriCagri; // C'nin çağıracağı Dart fonksiyonu
  static _VsnD? _vsn; // libc vsnprintf

  /// Seçeneklere bizim hata bildiricimizi bağlar (yorumlayıcı bu seçeneklerle oluşturulmadan önce).
  static void bagla(InterpreterOptions secenek) {
    final lib = DynamicLibrary.open('libtensorflowlite_jni.so'); // LiteRT'nin Android kütüphanesi
    final kur = lib.lookupFunction<_KurC, _KurD>('TfLiteInterpreterOptionsSetErrorReporter');
    _geriCagri ??= NativeCallable<_BildiriciC>.isolateLocal(_bildir); // aynı iş parçacığında çağrılır
    try {
      _vsn ??= DynamicLibrary.open('libc.so').lookupFunction<_VsnC, _VsnD>('vsnprintf');
    } catch (_) {
      _vsn = null; // bulunamazsa yalnızca biçim metni saklanır
    }
    kur(secenek.base.cast(), _geriCagri!.nativeFunction, nullptr);
  }

  /// LiteRT her hata mesajında bunu çağırır.
  static void _bildir(Pointer<Void> kullanici, Pointer<Utf8> bicim, Pointer<Void> argumanlar) {
    var metin = bicim.toDartString(); // en azından biçim metni
    final vsn = _vsn;
    if (vsn != null) {
      final tampon = calloc<Uint8>(1024).cast<Utf8>(); // 1 KB'lık metin tamponu
      vsn(tampon, 1024, bicim, argumanlar); // argümanları yerleştir
      metin = tampon.toDartString();
      calloc.free(tampon);
    }
    mesajlar.add(metin);
  }
}
