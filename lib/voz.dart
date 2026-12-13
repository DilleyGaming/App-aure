import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'i18n.dart';

/// Alguien ha pedido hablar con Auré (botón del asistente, widget, acceso directo):
/// la pantalla de Auré escucha en cuanto lo ve.
final pedirEscucha = ValueNotifier<int>(0);

/// La voz de Auré en la app: escuchar por el micrófono y responder en voz alta.
class Voz extends ChangeNotifier {
  Voz._();

  static final Voz i = Voz._();
  static const _almacen = FlutterSecureStorage();

  final SpeechToText _oido = SpeechToText();
  final FlutterTts _habla = FlutterTts();
  bool _oidoListo = false;

  bool escuchando = false;
  bool hablando = false;

  /// Preferencia: responder en voz alta cuando le hablas.
  bool responderEnVoz = true;

  /// Voz elegida (nombre de la voz del sistema; null = la de por defecto), tono y velocidad.
  String? vozElegida;
  double tono = 1.0;
  double velocidad = 0.5;

  /// Tras contestar, sigue escuchando unos segundos para poder seguir hablando sin tocar nada.
  bool modoConversacion = true;

  /// Las órdenes sencillas ("enciende la luz") se confirman con un sonido en vez de con una frase.
  bool confirmarConSonido = true;

  final AudioPlayer _sonido = AudioPlayer();

  String get _idiomaVoz => switch (I18n.i.idioma) {
        Idioma.es => 'es-ES',
        Idioma.en => 'en-GB',
        Idioma.ar => 'ar-AE',
        Idioma.fr => 'fr-FR',
        Idioma.ru => 'ru-RU',
        Idioma.hi => 'hi-IN',
      };

  Future<void> cargar() async {
    responderEnVoz = (await _almacen.read(key: 'responder_en_voz')) != '0';
    vozElegida = await _almacen.read(key: 'voz_nombre');
    tono = double.tryParse(await _almacen.read(key: 'voz_tono') ?? '') ?? 1.0;
    velocidad = double.tryParse(await _almacen.read(key: 'voz_velocidad') ?? '') ?? 0.5;
    modoConversacion = (await _almacen.read(key: 'modo_conversacion')) != '0';
    confirmarConSonido = (await _almacen.read(key: 'confirmar_sonido')) != '0';
    try {
      await _sonido.setReleaseMode(ReleaseMode.stop);
      await _sonido.setPlayerMode(PlayerMode.lowLatency);
    } catch (_) {}
    // La primera vez elige sola la voz más natural del móvil (las de Google "con internet").
    if (vozElegida == null && await _almacen.read(key: 'voz_auto') == null) {
      await _almacen.write(key: 'voz_auto', value: '1');
      final natural = await _vozMasNatural();
      if (natural != null) await elegirVoz(natural.$1, natural.$2);
    }
    try {
      await _habla.setSpeechRate(velocidad);
      await _habla.setPitch(tono);
      // Así sabemos cuándo termina cada frase (para no pisar el "un momento" con la respuesta).
      await _habla.awaitSpeakCompletion(true);
      _habla.setStartHandler(() {
        hablando = true;
        notifyListeners();
      });
      _habla.setCompletionHandler(() {
        hablando = false;
        notifyListeners();
      });
      _habla.setCancelHandler(() {
        hablando = false;
        notifyListeners();
      });
      _habla.setErrorHandler((_) {
        hablando = false;
        notifyListeners();
      });
    } catch (_) {
      // Sin voz en este dispositivo: la app sigue funcionando por escrito.
    }
  }

  Future<(String, String)?> _vozMasNatural() async {
    final todas = await voces();
    final region = _idiomaVoz.toLowerCase();
    final buenas = todas.where((v) => v.$1.contains('network') && v.$2.toLowerCase().replaceAll('_', '-') == region).toList();
    if (buenas.isEmpty) return null;
    // Las voces femeninas de Google para España suelen ser la "a" y la "c".
    for (final preferida in ['x-eea-network', 'x-eec-network']) {
      for (final v in buenas) {
        if (v.$1.contains(preferida)) return v;
      }
    }
    return buenas.first;
  }

  Future<void> cambiarModoConversacion(bool valor) async {
    modoConversacion = valor;
    notifyListeners();
    await _almacen.write(key: 'modo_conversacion', value: valor ? '1' : '0');
  }

  Future<void> cambiarConfirmarConSonido(bool valor) async {
    confirmarConSonido = valor;
    notifyListeners();
    await _almacen.write(key: 'confirmar_sonido', value: valor ? '1' : '0');
  }

  /// Sonido suave de "hecho".
  Future<void> pitido() async {
    try {
      await _sonido.stop();
      await _sonido.play(AssetSource('sonidos/hecho.wav'), volume: 0.7);
    } catch (_) {}
  }

  Future<void> cambiarResponderEnVoz(bool valor) async {
    responderEnVoz = valor;
    notifyListeners();
    await _almacen.write(key: 'responder_en_voz', value: valor ? '1' : '0');
  }

  /// Voces del sistema para el idioma actual: lista de (nombre, idioma).
  Future<List<(String, String)>> voces() async {
    try {
      final todas = await _habla.getVoices;
      final prefijo = _idiomaVoz.split('-').first.toLowerCase();
      final lista = <(String, String)>[];
      if (todas is List) {
        for (final v in todas) {
          if (v is Map) {
            final nombre = v['name']?.toString();
            final locale = v['locale']?.toString() ?? '';
            if (nombre != null && locale.toLowerCase().startsWith(prefijo)) lista.add((nombre, locale));
          }
        }
      }
      lista.sort((a, b) => a.$1.compareTo(b.$1));
      return lista;
    } catch (_) {
      return [];
    }
  }

  Future<void> elegirVoz(String? nombre, String? locale) async {
    vozElegida = nombre;
    notifyListeners();
    if (nombre == null) {
      await _almacen.delete(key: 'voz_nombre');
      await _almacen.delete(key: 'voz_locale');
    } else {
      await _almacen.write(key: 'voz_nombre', value: nombre);
      await _almacen.write(key: 'voz_locale', value: locale ?? _idiomaVoz);
    }
  }

  Future<void> cambiarTono(double v) async {
    tono = v;
    notifyListeners();
    await _almacen.write(key: 'voz_tono', value: v.toStringAsFixed(2));
  }

  Future<void> cambiarVelocidad(double v) async {
    velocidad = v;
    notifyListeners();
    await _almacen.write(key: 'voz_velocidad', value: v.toStringAsFixed(2));
  }

  /// Sin internet: las voces «de Google con internet» no suenan; se usa la del propio móvil,
  /// y el reconocimiento de voz se intenta hacer en el móvil.
  bool sinInternet = false;

  /// Aplica voz, tono y velocidad antes de hablar.
  String? _vozPreparada;

  Future<void> _prepararVoz() async {
    // Solo se reconfigura si algo cambió: cada ajuste es una llamada al sistema y retrasa la respuesta.
    final clave = '$_idiomaVoz|$vozElegida|$tono|$velocidad|$sinInternet';
    if (clave == _vozPreparada) return;
    _vozPreparada = clave;
    await _habla.setLanguage(_idiomaVoz);
    final nombre = vozElegida;
    if (nombre != null && !(sinInternet && nombre.contains('network'))) {
      final locale = await _almacen.read(key: 'voz_locale') ?? _idiomaVoz;
      // Solo si la voz es del idioma actual (si cambias de idioma, vuelve a la de por defecto).
      if (locale.toLowerCase().startsWith(_idiomaVoz.split('-').first.toLowerCase())) {
        await _habla.setVoice({'name': nombre, 'locale': locale});
      }
    }
    await _habla.setPitch(tono);
    await _habla.setSpeechRate(velocidad);
  }

  Future<bool> _prepararOido() async {
    if (_oidoListo) return true;
    try {
      _oidoListo = await _oido.initialize(
        onStatus: (estado) {
          if (estado == 'done' || estado == 'notListening') {
            escuchando = false;
            notifyListeners();
          }
        },
        onError: (_) {
          escuchando = false;
          notifyListeners();
        },
      );
    } catch (_) {
      _oidoListo = false;
    }
    return _oidoListo;
  }

  /// Empieza a escuchar. Devuelve false si este dispositivo no tiene reconocimiento de voz.
  Future<bool> escuchar({
    required void Function(String texto) alOir,
    required void Function(String texto) alTerminar,
    Duration durante = const Duration(seconds: 20),
    Duration silencio = const Duration(seconds: 2),
  }) async {
    if (!await _prepararOido()) return false;
    await callar();
    escuchando = true;
    notifyListeners();
    void resultado(dynamic r) {
      if (r.finalResult == true) {
        escuchando = false;
        notifyListeners();
        alTerminar(r.recognizedWords as String);
      } else {
        alOir(r.recognizedWords as String);
      }
    }

    Future<void> oir(bool enElMovil) => _oido.listen(
          localeId: _idiomaVoz.replaceAll('-', '_'),
          listenFor: durante,
          pauseFor: silencio,
          listenOptions: SpeechListenOptions(onDevice: enElMovil, partialResults: true),
          onResult: resultado,
        );
    try {
      await oir(sinInternet);
    } catch (_) {
      // Sin internet y sin el idioma descargado en el móvil: se intenta de la forma normal.
      try {
        if (!sinInternet) rethrow;
        await oir(false);
      } catch (_) {
        escuchando = false;
        notifyListeners();
        return false;
      }
    }
    return true;
  }

  Future<void> dejarDeEscuchar() async {
    try {
      await _oido.stop();
    } catch (_) {}
    escuchando = false;
    notifyListeners();
  }

  static const _frasesEspera = <Idioma, List<String>>{
    Idioma.es: [
      'Un momento.', 'Déjame ver.', 'Ahora mismo lo miro.', 'Dame un segundo.', 'Vale, lo compruebo.',
      'Enseguida.', 'Voy.', 'Lo miro.', 'Un segundito.', 'Marchando.', 'Ahora te digo.', 'Dame un instante.',
      'Déjame pensar.', 'Ya voy.', 'Ahora lo reviso.', 'Lo consulto.', 'Un instante, por favor.', 'Estoy en ello.',
    ],
    Idioma.en: [
      'One moment.', 'Let me check.', 'Just a second.', 'On it.', 'Right away.', 'Let me see.',
      'Give me a second.', 'Checking now.', 'Hold on.', 'Let me think.',
    ],
    Idioma.ar: ['لحظة من فضلك.', 'دعني أتحقق.', 'ثانية واحدة.', 'حالاً.', 'أنا أتحقق الآن.', 'لحظة واحدة.'],
    Idioma.fr: ['Un instant.', 'Je regarde.', 'Une seconde.', 'Tout de suite.', 'Je vérifie.', 'Laissez-moi voir.'],
    Idioma.ru: ['Одну минуту.', 'Сейчас посмотрю.', 'Секунду.', 'Уже проверяю.', 'Момент.', 'Сейчас.'],
    Idioma.hi: ['एक पल।', 'मैं देखता हूँ।', 'बस एक सेकंड।', 'अभी देखता हूँ।', 'ज़रा रुकिए।'],
  };
  final _azar = Random();
  final List<String> _ultimasEsperas = [];
  Future<void>? _espera;

  /// Frase corta mientras la IA piensa ("Un momento", "Déjame ver"…), para que no haya silencio.
  void decirEspera() {
    if (!responderEnVoz || _espera != null) return;
    final frases = _frasesEspera[I18n.i.idioma] ?? _frasesEspera[Idioma.es]!;
    // No repite ninguna de las últimas frases dichas.
    final libres = frases.where((f) => !_ultimasEsperas.contains(f)).toList();
    final frase = (libres.isEmpty ? frases : libres)[_azar.nextInt((libres.isEmpty ? frases : libres).length)];
    _ultimasEsperas.add(frase);
    final memoria = (frases.length / 2).floor().clamp(1, 8);
    while (_ultimasEsperas.length > memoria) {
      _ultimasEsperas.removeAt(0);
    }
    _espera = () async {
      try {
        await _prepararVoz();
        await _habla.speak(frase);
      } catch (_) {}
      _espera = null;
    }();
  }

  /// Dice un texto en voz alta (si la preferencia está activada o se fuerza).
  Future<void> decir(String texto, {bool forzar = false}) async {
    // Si estaba diciendo "un momento", espera a que acabe para no cortarlo.
    final espera = _espera;
    if (espera != null) {
      await espera.timeout(const Duration(seconds: 4), onTimeout: () {});
      _espera = null;
    }
    if (texto.trim().isEmpty || (!responderEnVoz && !forzar)) return;
    try {
      await _prepararVoz();
      await _habla.speak(texto);
    } catch (_) {}
  }

  Future<void> _cola = Future.value();
  int _generacion = 0;

  /// Dice una frase detrás de la anterior (para ir hablando mientras la IA sigue escribiendo).
  Future<void> encolar(String frase) {
    final gen = _generacion;
    _cola = _cola.then((_) async {
      if (gen != _generacion) return;
      await decir(frase);
    });
    return _cola;
  }

  /// Espera a que termine todo lo que tiene pendiente de decir.
  Future<void> get terminado => _cola;

  Future<void> callar() async {
    _generacion++;
    _cola = Future.value();
    _espera = null;
    try {
      await _habla.stop();
    } catch (_) {}
    hablando = false;
  }
}
